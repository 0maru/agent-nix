#!/usr/bin/env bash
# Test the download boundary with inert archives, including a corrupt response.
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd)/scripts/android-tools.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export HOME="$tmp/home" PATH="$tmp/mock:$PATH"
mkdir -p home mock cmdline-tools/bin
printf 'Pkg.Revision=20.0\n' >cmdline-tools/source.properties
touch cmdline-tools/bin/{sdkmanager,avdmanager}
chmod +x cmdline-tools/bin/*
zip -qr good.zip cmdline-tools
sha=$(shasum -a 256 good.zip | cut -d' ' -f1)
sed -E "s/sha=[0-9a-f]{64}/sha=$sha/" "$src" >test.sh
cat > mock/curl <<'EOF2'
#!/usr/bin/env bash
set -eu
[[ $7 == -o && $9 == https://dl.google.com/android/repository/commandlinetools-*-14742923_latest.zip ]]
echo fetch >>calls
cp response "$8"
EOF2
chmod +x mock/curl
reject() { if bash test.sh "$@" >output 2>&1; then echo "unexpected success: $*"; exit 1; fi; }
bash test.sh plan >output
reject check
reject apply <<<no
[[ ! -e calls && ! -e home/.local ]]
echo bad >response
reject apply <<<yes
cp good.zip response
bash test.sh apply <<<yes >output
bash test.sh check >output
bash test.sh apply </dev/null >output
[[ $(wc -l <calls) -eq 2 ]]
echo 'Android CLI: offline tests passed'
