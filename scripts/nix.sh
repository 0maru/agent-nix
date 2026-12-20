#!/usr/bin/env bash
# libgit2 in some Nix builds cannot read SHA-256 Git repositories.
# Stage only the three declared inputs. Never import .git or local credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for file in flake.nix flake.lock home.nix; do
  [[ -f $file && ! -L $file ]] || { printf 'Invalid flake input: %s\n' "$file" >&2; exit 1; }
  cp "$file" "$tmp/"
done
src="path:$tmp"
run_nix() { nix --extra-experimental-features 'nix-command flakes' "$@"; }
case "${1:-}" in
  check) shift; run_nix flake check --no-update-lock-file "$@" "$src" ;;
  lint)
    run_nix develop --no-update-lock-file "$src#ci" -c shellcheck -S warning setup.sh scripts/*.sh tests/*.sh
    run_nix develop --no-update-lock-file "$src#ci" -c actionlint
    run_nix develop --no-update-lock-file "$src#ci" -c gitleaks git --redact ;;
  build)
    name=$2
    shift 2
    run_nix build --no-update-lock-file "$@" "$src#homeConfigurations.$name.activationPackage" ;;
  *) echo 'usage: nix.sh check [options] | lint | build <profile-system> [options]' >&2; exit 2 ;;
esac
