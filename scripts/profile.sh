#!/usr/bin/env bash
# Share the tool list between plan, the installed profile check and CI.
set -euo pipefail
fail() { printf 'profile: %s\n' "$*" >&2; exit 1; }
mode=${1:-}
profile=${2:-}
case "$mode" in
  plan) [[ $# == 2 ]] || exit 2 ;;
  check-bin|apply|check) [[ $# == 3 && -d $3 ]] || exit 2; bin=$3 ;;
  *) exit 2 ;;
esac
case "$profile" in minimal|frontend|mobile) ;; *) exit 2 ;; esac

tools=(git rg fd jq home-manager)
if [[ $profile != minimal ]]; then
  tools+=(gh ghq yq tmux tree unzip actionlint shellcheck gitleaks
    node pnpm rex claude codex agent-browser playwright
    python3 uv go aws cdk gcloud k9s mise)
  runtimes=(terraform opentofu)
  commands=(terraform tofu)
fi
if [[ $profile == mobile ]]; then
  tools+=(java maestro)
  runtimes+=(flutter)
  commands+=(flutter dart)
  if [[ $(uname -s) == Darwin ]]; then tools+=(ruby bundle pod); fi
fi
printf 'Home Manager CLI: %s\n' "${tools[*]}"
if [[ $profile != minimal ]]; then printf 'mise: %s (CLI: %s)\n' "${runtimes[*]}" "${commands[*]}"; fi
if [[ $mode == plan ]]; then exit 0; fi
for tool in "${tools[@]}"; do
  [[ -x "$bin/$tool" ]] || fail "$tool が見つかりません。選択したプロファイルを確認してください。"
done
if [[ $mode == check-bin || $profile == minimal ]]; then exit 0; fi

# Do not use the checkout's mise config or install tools from other projects.
cd "$HOME"
[[ -r .config/mise/config.toml ]] || fail 'Home Manager の mise 設定がありません。'
if [[ $mode == apply ]]; then
  MISE_HTTP_TIMEOUT=${MISE_HTTP_TIMEOUT:-900} "$bin/mise" install "${runtimes[@]}"
  "$bin/mise" reshim
fi
for cmd in "${commands[@]}"; do
  path=$(MISE_OFFLINE=1 MISE_AUTO_INSTALL=false "$bin/mise" which "$cmd") ||
    fail "mise で $cmd を解決できません。agent apply を確認してください。"
  [[ -x "$path" && -x ".local/share/mise/shims/$cmd" ]] || fail "$cmd が未導入です。"
done
