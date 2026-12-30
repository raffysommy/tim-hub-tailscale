#!/bin/bash
# Builds tailscaled (with the CLI included) for the TIM Hub.
#   ./build.sh         router binary -> build/tailscaled
#   ./build.sh lab     amd64 binaries for lab/run.sh -> build/lab/
set -euo pipefail
VERSION=${VERSION:-1.106.7}
HERE=$(cd "$(dirname "$0")" && pwd); SRC=$HERE/build/src-$VERSION
PATCH=$HERE/patches/tailscale-v$VERSION-ppp.patch
[ -f "$PATCH" ] || { echo "missing $PATCH: port the patch first"; exit 1; }
if [ ! -e "$SRC/.patched" ]; then
  rm -rf "$SRC"; mkdir -p "$HERE/build"
  git clone -q --depth 1 -c advice.detachedHead=false -b "v$VERSION" https://github.com/tailscale/tailscale "$SRC"
  git -C "$SRC" apply --check "$PATCH"; git -C "$SRC" apply "$PATCH"; touch "$SRC/.patched"
fi
cd "$SRC"; export CGO_ENABLED=0 GOFLAGS=-mod=mod GOOS=linux
LD="-s -w -X tailscale.com/version.longStamp=$VERSION-ppp -X tailscale.com/version.shortStamp=$VERSION"
if [ "${1:-}" = lab ]; then
  mkdir -p "$HERE/build/lab"
  GOARCH=amd64 go build -trimpath -buildvcs=false -ldflags "$LD" -o "$HERE/build/lab/" ./cmd/tailscaled ./cmd/tailscale ./cmd/derper
  ls -l "$HERE/build/lab"
else
  OMIT=aws,bird,tap,kube,completion,tpm,systray,dbus,networkmanager,resolved,desktop_sessions,synology,clientupdate
  GOARCH=arm GOARM=5 go build -trimpath -buildvcs=false -tags "ts_include_cli,ts_omit_${OMIT//,/,ts_omit_}" -ldflags "$LD" -o "$HERE/build/tailscaled" ./cmd/tailscaled
  ls -l "$HERE/build/tailscaled"
fi
