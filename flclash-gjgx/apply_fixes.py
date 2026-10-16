#!/usr/bin/env python3
from pathlib import Path
import shutil,sys
kit=Path(__file__).resolve().parents[1]
host=Path(sys.argv[1]).resolve();core=Path(sys.argv[2]).resolve()
for src,dst in [(kit/'flclash-viewTurbo/shadowaead',host/'core/sing-shadowsocks2-viewturbo/shadowaead'),(kit/'flclash-oppa/adapter/outbound',core/'adapter/outbound')]:
 assert dst.is_dir(),f'expected source tree missing: {dst}'
 for p in src.glob('*.go'):
  if src.name=='shadowaead' and p.name not in ['method.go','vt_auth.go','vt_user_test.go']:continue
  shutil.copy2(p,dst/p.name)
print('PASS: active host VT module and actual Mihomo OPPA outbound synchronized')
