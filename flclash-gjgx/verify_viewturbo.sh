#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../flclash-viewTurbo" && pwd)
cd "$ROOT"
[ -f go.mod ]
rg -q 'vtKDFPassword = "password"' shadowaead/vt_auth.go
rg -q 'strings.EqualFold' shadowaead/vt_auth.go
rg -q 'vtAuthToken' shadowaead/method.go
rg -q 'requestBuffer.Bytes\(\)\[0\] \^= 0xff' shadowaead/method.go
! rg -q 'const vtToken|password#viewTurbo|fixed.*2n6LtY0nIPV2' "$ROOT/README.md" "$ROOT/shadowaead"/*.go
GOTOOLCHAIN=local go test ./...
printf '%s\n' 'ViewTurbo source and tests: PASS'
