#!/usr/bin/env python3
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DIST = ROOT / 'dist'
FIXTURE = 'test/fixtures/mg/profile.yaml'
PATCH = 'patches/concord-mg.patch'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True, encoding='utf-8').strip()


def digest(data):
    sha = hashlib.sha256()
    for block in iter(lambda: data.read(1024 * 1024), b''):
        sha.update(block)
    return sha.hexdigest()


def file_sha(path):
    with path.open('rb') as data:
        return digest(data)


def member_sha(archive, name):
    with archive.open(name) as data:
        return digest(data)


def check_elf64(data, machine, types=(3,)):
    return (len(data) >= 64 and data[:7] == b'\x7fELF\x02\x01\x01'
            and struct.unpack_from('<H', data, 16)[0] in types
            and struct.unpack_from('<H', data, 18)[0] == machine)


def check_x64_pe(data):
    if len(data) < 64 or data[:2] != b'MZ':
        return False
    pe = struct.unpack_from('<I', data, 60)[0]
    return (64 <= pe <= len(data) - 26 and data[pe:pe+6] == b'PE\0\0\x64\x86'
            and struct.unpack_from('<H', data, pe + 24)[0] == 0x20B)


def version():
    name = re.search(r'^version:\s*(\d+\.\d+\.\d+)\+',
                     (ROOT / 'pubspec.yaml').read_text(), re.M)[1]
    return name, int(os.environ['GITHUB_RUN_NUMBER'])


def verify_apk(archive, path, build, signing, expected_cert):
    needed = {'libapp.so', 'libflutter.so', 'libconcord.so', 'libcore_jni.so', 'librust_api.so'}
    libs = {name for name in archive.namelist() if name.startswith('lib/') and name.endswith('.so')}
    require({f'lib/arm64-v8a/{name}' for name in needed} <= libs, 'APK missing native runtime files')
    for name in sorted(libs):
        require(re.fullmatch(r'lib/arm64-v8a/[^/]+\.so', name), f'unexpected APK ABI: {name}')
        with archive.open(name) as native:
            require(check_elf64(native.read(64), 183), f'not AArch64 ELF64: {name}')
    assets = 'assets/flutter_assets/'
    for name in ('AndroidManifest.xml', 'classes.dex', assets + 'assets/data/GEOSITE.dat',
                 assets + 'assets/data/GEOIP.metadb'):
        require(archive.getinfo(name).file_size > 0, f'empty APK member: {name}')
    require(member_sha(archive, assets + 'concord/assets/ca-certificates.crt')
            == os.environ['CA_BUNDLE_SHA256'], 'APK carries a different CA bundle')

    native_hashes = {}
    for name in ('libconcord.so', 'libcore_jni.so'):
        source = ROOT / 'build/core/cargo/jniLibs/arm64-v8a' / name
        packaged = member_sha(archive, f'lib/arm64-v8a/{name}')
        source_sha = file_sha(source)
        require(packaged == source_sha, f'{name} differs from the Cargo-built library')
        native_hashes[name] = {'cargo_sha256': source_sha, 'packaged_sha256': packaged}

    tools = Path(os.environ['ANDROID_HOME']) / 'build-tools' / os.environ['ANDROID_BUILD_TOOLS']
    badging = run(str(tools / 'aapt2'), 'dump', 'badging', str(path))
    pkg = re.search(r"^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", badging, re.M)
    base, _ = version()
    identity, label = android_identity(signing)
    require(pkg and pkg.groups() == (identity, str(build + 2000), base), 'wrong APK identity/version')
    require(re.search(rf"^application-label:'{re.escape(label)}'$", badging, re.M), 'wrong APK label')
    require(re.search(r"^native-code: 'arm64-v8a'$", badging, re.M), 'AAPT ABI does not match')
    report = run(str(tools / 'apksigner'), 'verify', '--verbose', '--print-certs', str(path))
    signer = r'(?:Signer #\d+|V(?:2|3(?:\.\d+)?) Signer[^:\n]*):?'
    certs = {digest.lower() for digest in re.findall(
        rf'^{signer} certificate SHA-256 digest: ([a-fA-F0-9]{{64}})$', report, re.M)}
    require(re.search(r'^Number of signers: 1$', report, re.M) and len(certs) == 1 and
            re.search(r'^Verified using v[23](?:\.\d+)? scheme .*: true$', report, re.M),
            'expected one APK signer and a valid v2/v3 signature')
    cert = next(iter(certs))
    dns = re.findall(rf'^{signer} certificate DN: ([^\n]+)$', report, re.M)
    require((signing == 'release' and cert == expected_cert) or
            (signing == 'debug' and dns and all(
                re.search(r'(?:^|,\s*)CN=Android Debug(?:,|$)', dn) for dn in dns)),
            'APK signer differs from the selected signing mode')
    return {'application_id': identity, 'application_label': label,
            'version_name': base, 'version_code': build + 2000,
            'signature': signing, 'certificate_sha256': cert, 'native': native_hashes}


def android_identity(signing):
    require(signing in ('release', 'debug'), 'unexpected APK signing mode')
    return ('com.follow.clash.rs', 'FlClash RS') if signing == 'release' else (
        'com.follow.clash.rs.mg.dev', 'FlClash MG')


def verify_windows(archive, base, build, channel):
    pe = ('FlClash-MG.exe', 'FlClashCore.exe', 'FlClashHelperService.exe',
          'flutter_windows.dll', 'rust_api.dll', 'vcruntime140.dll')
    for name in pe:
        require(check_x64_pe(archive.read(name)), f'not x64 PE32+: {name}')
    with archive.open('data/app.so') as app:
        require(check_elf64(app.read(64), 62, types=(2, 3)), 'not x86-64 Flutter AOT ELF64')
    require(member_sha(archive, 'EnableLoopback.exe') == file_sha(ROOT / 'windows/EnableLoopback.exe'),
            'bundled EnableLoopback tool differs from source')
    assets = 'data/flutter_assets/'
    for name in ('EnableLoopback.exe', 'data/icudtl.dat', assets + 'assets/data/GEOSITE.dat',
                 assets + 'assets/data/GEOIP.metadb'):
        require(archive.getinfo(name).file_size > 0, f'empty ZIP member: {name}')
    require(member_sha(archive, assets + 'concord/assets/ca-certificates.crt')
            == os.environ['CA_BUNDLE_SHA256'], 'ZIP carries a different CA bundle')
    require('unins000.exe' not in archive.namelist(), 'expected a portable bundle')
    core_sha = member_sha(archive, 'FlClashCore.exe')
    require(json.loads(archive.read('manifest.json')) == {'coreSha256': core_sha}, 'wrong Core manifest')
    for name in ('FlClashCore.exe', 'FlClashHelperService.exe', 'manifest.json'):
        require(member_sha(archive, name) == file_sha(ROOT / 'libclash/windows' / name),
                f'{name} differs from the build hook output')

    with tempfile.TemporaryDirectory() as staging:
        files = ['FlClash-MG.exe', 'FlClashCore.exe', 'FlClashHelperService.exe']
        for name in files:
            (Path(staging) / name).write_bytes(archive.read(name))
        signatures = {}
        for name in files:
            exe = Path(staging) / name
            command = ('$f = Get-Item -LiteralPath $env:MG_VERIFY_PE; '
                       '$s = Get-AuthenticodeSignature -LiteralPath $f.FullName; '
                       '@{status=[string]$s.Status; product=$f.VersionInfo.ProductName; '
                       'description=$f.VersionInfo.FileDescription; '
                       'major=$f.VersionInfo.FileMajorPart; minor=$f.VersionInfo.FileMinorPart; '
                       'patch=$f.VersionInfo.FileBuildPart; build=$f.VersionInfo.FilePrivatePart} | ConvertTo-Json -Compress')
            info = json.loads(subprocess.check_output(
                ['pwsh', '-NoProfile', '-NonInteractive', '-Command', command],
                env={**os.environ, 'MG_VERIFY_PE': str(exe)}, text=True, encoding='utf-8'))
            require(info['status'] == 'NotSigned', f'unexpected Authenticode status for {name}: {info["status"]}')
            signatures[name] = info['status']
            if name == 'FlClash-MG.exe':
                version_parts = [info[key] for key in ('major', 'minor', 'patch', 'build')]
                require(info['product'] == 'clash.rs.mg' and version_parts == [*map(int, base.split('.')), build],
                        'wrong Windows product identity/version')
                label = 'FlClash RS' if channel == 'stable' else 'FlClash MG'
                require(info['description'] == label, 'wrong Windows display name')
        report = json.loads(run(str(Path(staging) / 'FlClashCore.exe'), '-t', '-c', str(ROOT / FIXTURE)))
        warnings = report.get('warnings')
        require(isinstance(warnings, list) and
                [(w.get('code'), w.get('path')) for w in warnings] == [('proxy_option', 'proxies[6]')],
                f'unexpected packaged Concord profile diagnostics: {report}')
    return {'format': 'portable', 'application_label': label,
            'signature_status': signatures, 'core_sha256': core_sha,
            'profile_check': 'concord -t', 'profile_warnings': warnings}


def verify_archive(archive, *, android):
    names = [m.filename.rstrip('/') for m in archive.infolist()]
    require(len(set(names)) == len(names), 'duplicate package entries')
    # APK resource names are case-sensitive. A Windows ZIP is extracted onto disk.
    if not android:
        require(len({name.casefold() for name in names}) == len(names),
                'case-insensitive collision in Windows package')
    require(all(not name.startswith('/') and '\\' not in name and ':' not in name and
                all(p not in ('', '.', '..') for p in name.split('/')) for name in names),
            'unsafe path in package')
    corrupt_member = archive.testzip()
    require(corrupt_member is None, f'corrupt package member: {corrupt_member}')


def main():
    target, *args = sys.argv[1:]
    base, build = version()
    commit = os.environ['GITHUB_SHA']
    require(run('git', 'rev-parse', 'HEAD') == commit, 'wrong app checkout')
    patched_tree = run('git', '-C', 'concord', 'write-tree')
    require(patched_tree == os.environ['MG_TESTED_TREE'], 'wrong Concord source tree')
    dirty = run('git', '-C', 'concord', 'diff', '--name-only')
    require(dirty == 'assets/ca-certificates.crt', 'unexpected Concord working tree changes')
    require(run('git', '-C', 'concord', 'rev-parse', 'HEAD') == os.environ['MG_CONCORD_PIN'], 'wrong Concord pin')
    require(run('git', '-C', 'plugins/prism_ui', 'rev-parse', 'HEAD') == os.environ['MG_PRISM_PIN'], 'wrong Prism UI pin')
    require(file_sha(ROOT / 'concord/assets/ca-certificates.crt') == os.environ['CA_BUNDLE_SHA256'], 'wrong build CA')

    android = target == 'android-arm64-v8a'
    require(android or target == 'windows-x64', f'unknown build target: {target}')
    platform = 'android' if android else 'windows'
    arch = 'arm64' if android else 'amd64'
    form = None if android else 'portable'
    suffix = 'apk' if android else 'portable.zip'
    label = f'{base}-rs.mg.{build}.{commit[:8]}'
    channel = 'pre'
    if os.environ.get('GITHUB_REF_TYPE') == 'tag':
        tag = os.environ['GITHUB_REF_NAME']
        require(re.fullmatch(rf'v{re.escape(base)}-rs\.mg\.[1-9][0-9]*', tag),
                'invalid MG release tag')
        require(not android or (len(args) == 2 and args[0] == 'release'),
                'stable MG APK requires release signing')
        label = tag[1:]
        channel = 'stable'
    filename = f'FlClash-{label}-{platform}-{arch}-{suffix}' if form else f'FlClash-{label}-{platform}-{arch}.apk'
    sums = f'FlClash-{label}-SHA256SUMS'
    require({p.name for p in DIST.iterdir()} == {filename, sums, 'manifest.json'}, 'unexpected files in dist')
    path = DIST / filename
    verified_hash = file_sha(path)
    metadata = json.loads((DIST / 'manifest.json').read_text(encoding='utf-8'))
    require(metadata == {'checksums': sums, 'artifacts': [{
        'name': filename, 'sha256': verified_hash, 'size': path.stat().st_size, 'line': 'rs',
        'version': label, 'channel': channel, 'os': platform, 'arch': arch, 'form': form, 'commit': commit,
    }]}, 'packager manifest does not describe this artifact')
    require((DIST / sums).read_text(encoding='utf-8') == f'{verified_hash}  {filename}\n', 'incorrect SHA256SUMS')
    with zipfile.ZipFile(path) as archive:
        verify_archive(archive, android=android)
        if android:
            signing, cert = args
            report = verify_apk(archive, path, build, signing, cert)
        else:
            require(not args, 'unexpected Windows arguments')
            report = verify_windows(archive, base, build, channel)

    provenance = {
        'app_sha': commit,
        'ref': os.environ['GITHUB_REF'],
        'workflow_run': f"{os.environ['GITHUB_SERVER_URL']}/{os.environ['GITHUB_REPOSITORY']}"
                        f"/actions/runs/{os.environ['GITHUB_RUN_ID']}/attempts/{os.environ['GITHUB_RUN_ATTEMPT']}",
        'concord_base': os.environ['MG_CONCORD_PIN'],
        'concord_patched_tree': patched_tree,
        'concord_patch_sha256': file_sha(ROOT / PATCH),
        'prism_ui_sha': os.environ['MG_PRISM_PIN'],
        'fixture_sha256': file_sha(ROOT / FIXTURE),
        'fixture_test_sha256': file_sha(ROOT / 'test/fixtures/mg/profile_gate.rs'),
        'ca_bundle_sha256': os.environ['CA_BUNDLE_SHA256'],
        'flutter_version': os.environ['FLUTTER_VERSION'],
        'concord_toolchain': (ROOT / 'concord/rust-toolchain.toml').read_text().splitlines()[1],
        'build_number': build,
        'target': target,
        'artifact': filename,
        'artifact_sha256': verified_hash,
        'verification': report,
    }
    if android:
        provenance['ndk_version'] = os.environ['ANDROID_NDK_VERSION']
        provenance['android_build_tools'] = os.environ['ANDROID_BUILD_TOOLS']
    (DIST / 'build-provenance.json').write_text(json.dumps(provenance, indent=2) + '\n', encoding='utf-8')
    print(f'{verified_hash}  {filename}')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    try:
        main()
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        sys.exit(f'MG package verification failed: {error}')
