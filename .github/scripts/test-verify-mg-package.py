import importlib.util
import io
import unittest
import warnings
import zipfile
from pathlib import Path

path = Path(__file__).with_name('verify-mg-package.py')
spec = importlib.util.spec_from_file_location('verify_mg_package', path)
verifier = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verifier)


class ArchivePaths(unittest.TestCase):
    def test_stable_and_dev_identities(self):
        self.assertEqual(verifier.android_identity('release'), ('com.follow.clash.rs', 'FlClash RS'))
        self.assertEqual(verifier.android_identity('debug'), ('com.follow.clash.rs.mg.dev', 'FlClash MG'))

    def verify(self, names, *, android):
        container = io.BytesIO()
        with warnings.catch_warnings():
            warnings.filterwarnings('ignore', message='Duplicate name:')
            with zipfile.ZipFile(container, 'w') as archive:
                for name in names:
                    archive.writestr(name, b'fixture')
        with zipfile.ZipFile(container) as archive:
            verifier.verify_archive(archive, android=android)

    def test_apk_accepts_case_distinct_android_resources(self):
        self.verify(['res/QZ.xml', 'res/qz.xml'], android=True)

    def test_windows_rejects_case_insensitive_collision(self):
        with self.assertRaisesRegex(ValueError, 'case-insensitive collision'):
            self.verify(['data/QZ.xml', 'data/qz.xml'], android=False)

    def test_both_reject_actual_duplicates_and_traversal(self):
        for android in (True, False):
            with self.subTest(android=android):
                with self.assertRaisesRegex(ValueError, 'duplicate package entries'):
                    self.verify(['res/QZ.xml', 'res/QZ.xml'], android=android)
                with self.assertRaisesRegex(ValueError, 'unsafe path in package'):
                    self.verify(['res/../QZ.xml'], android=android)


if __name__ == '__main__':
    unittest.main()
