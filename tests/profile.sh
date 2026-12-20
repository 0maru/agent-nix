#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home"
bin="$sandbox/bin"
mkdir -p "$bin" "$HOME/.config/mise"
touch "$HOME/.config/mise/config.toml"
profile() { bash scripts/profile.sh "$1" "$2" "$bin" >/dev/null; }
reject() { if profile "$@" 2>/dev/null; then echo "unexpected success: $*"; exit 1; fi; }

for command in git rg fd jq home-manager; do ln -s /bin/sh "$bin/$command"; done
profile check minimal
reject check-bin frontend
for command in gh ghq yq tmux tree unzip actionlint shellcheck gitleaks \
  node pnpm rex claude codex agent-browser playwright python3 uv go aws cdk gcloud k9s; do
  ln -s /bin/sh "$bin/$command"
done
cat > "$bin/mise" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ $PWD == "$HOME" ]]
shims=.local/share/mise/shims
case "$1" in
  install)
    echo "$*" >> actions
    mkdir -p "$shims"
    for tool in "${@:2}"; do
      case "$tool" in
        terraform) ln -sf /bin/sh "$shims/terraform" ;;
        opentofu) ln -sf /bin/sh "$shims/tofu" ;;
        flutter) ln -sf /bin/sh "$shims/flutter"; ln -sf /bin/sh "$shims/dart" ;;
        *) exit 1 ;;
      esac
    done ;;
  reshim) echo reshim >> actions ;;
  which) [[ $MISE_OFFLINE == 1 && $MISE_AUTO_INSTALL == false ]]; echo "$HOME/$shims/$2" ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$bin/mise"
profile check-bin frontend
reject check frontend
[[ ! -e "$HOME/actions" ]]
profile apply frontend
profile check frontend
[[ $(cat "$HOME/actions") == $'install terraform opentofu\nreshim' ]]
reject check-bin mobile
for command in java maestro ruby bundle pod; do ln -s /bin/sh "$bin/$command"; done
profile check-bin mobile
reject check mobile
profile apply mobile
profile apply mobile
profile check mobile
[[ $(grep -c '^install terraform opentofu flutter$' "$HOME/actions") == 2 ]]
rm "$HOME/.local/share/mise/shims/dart"
reject check mobile
rm "$bin/cdk"
reject check-bin frontend
echo 'profiles: offline tests passed'
