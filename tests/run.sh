#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for f in setup.sh scripts/*.sh tests/*.sh; do bash -n "$f"; done
for test_file in tests/{mac,mac-power,apple,ubuntu,install-nix,profile,android-tools,android}.sh; do bash "$test_file"; done
for profile in minimal frontend mobile; do bash setup.sh agent plan "$profile"; done
bash setup.sh admin plan
reject() { if bash setup.sh "$@" >/dev/null 2>&1; then echo "unexpected success: $*"; exit 1; fi; }
reject other plan
reject agent plan unknown
reject admin invalid
reject agent apply unknown
HOME=/nonexistent reject agent check minimal
echo 'setup: offline tests passed'
