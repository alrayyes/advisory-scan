#!/usr/bin/env sh
# Runs a linter or toolchain the hooks need from its pinned image, so no machine
# installs its own copy. CI runs it the same way. Usage:
#   <this script> <tool> [command and args…]
# An image with an entrypoint (gitleaks, shellcheck, actionlint, goreleaser) takes the
# arguments directly. One without (hadolint, go, golangci-lint) takes its own
# command first: `hook-tool.sh golangci-lint golangci-lint run ./...`.
set -eu

tool=${1:?name a tool}
shift
go_cache=
case $tool in
gitleaks) repo='ghcr\.io/gitleaks/gitleaks' ;;
shellcheck) repo='koalaman/shellcheck' ;;
actionlint) repo='rhysd/actionlint' ;;
hadolint) repo='hadolint/hadolint' ;;
goreleaser) repo='goreleaser/goreleaser' ;;
go)
  repo='golang'
  go_cache=go
  ;;
golangci-lint)
  repo='golangci/golangci-lint'
  go_cache=lint
  ;;
*)
  echo "unknown hook tool: $tool" >&2
  exit 1
  ;;
esac

if ! command -v docker >/dev/null 2>&1; then
  echo "$tool runs from its image, and docker is not on PATH" >&2
  exit 1
fi

top=$(git rev-parse --show-toplevel)
# The pin is wherever the forge's bot reads it: a workflow or a Dockerfile.
image=$(cd "$top" && grep -rhoE "$repo:[^[:space:]]+@sha256:[0-9a-f]{64}" .forgejo .github 2>/dev/null | head -n 1) || true
if [ -z "$image" ]; then
  echo "no $tool image pinned by tag and digest under .forgejo or .github" >&2
  exit 1
fi

# A linked worktree keeps its git data outside the tree, and a commit hook names
# its own index, so both go in at the paths they have here.
common=$(cd "$(git rev-parse --git-common-dir)" && pwd -P)
set -- "$image" "$@"
for var in GIT_DIR GIT_INDEX_FILE; do
  if printenv "$var" >/dev/null; then
    set -- -e "$var" "$@"
  fi
done

# --user leaves HOME unset, and Go's cache defaults sit under /root, so each
# cache gets a directory made here first (Docker would make it as root) and the
# variable that points the toolchain at it.
if [ -n "$go_cache" ]; then
  cache=${XDG_CACHE_HOME:-$HOME/.cache}
  mkdir -p "$cache/go-build-docker" "$cache/go-mod-docker"
  set -- -e GOCACHE=/gocache -v "$cache/go-build-docker:/gocache" \
    -e GOMODCACHE=/gomod -v "$cache/go-mod-docker:/gomod" "$@"
  if [ "$go_cache" = lint ]; then
    mkdir -p "$cache/golangci-lint-docker"
    set -- -e GOLANGCI_LINT_CACHE=/lintcache -v "$cache/golangci-lint-docker:/lintcache" "$@"
  fi
fi
exec docker run --rm -i --user "$(id -u):$(id -g)" \
  -v "$top:$top" -v "$common:$common" -w "$(pwd -P)" "$@"
