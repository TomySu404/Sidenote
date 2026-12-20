#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
python3 Scripts/mock_api.py >"$work/mock.log" 2>&1 &
server=$!
cleanup() {
  kill "$server" 2>/dev/null || true
  wait "$server" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
for attempt in {1..30}; do
  if ! kill -0 "$server" 2>/dev/null; then cat "$work/mock.log"; exit 1; fi
  if curl --silent --noproxy '*' --output /dev/null http://127.0.0.1:18762; then break; fi
  sleep 0.1
done
SHIYE_LIBRARY="$work/Library" SHIYE_MOCK=1 swift test -j 4
