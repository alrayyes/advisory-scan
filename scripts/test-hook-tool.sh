#!/usr/bin/env sh
# hook-tool runs a hook's linter from the pinned image. A fake docker records
# what it was asked to run.
set -eu

# A hook run from a linked worktree exports GIT_DIR, and git obeys it over the
# directory it is told to work in.
for var in $(git rev-parse --local-env-vars); do unset "$var"; done

script=$(cd "$(dirname "$0")" && pwd)/hook-tool.sh
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT

failed=0
fail() {
  echo "FAIL: $1"
  failed=1
}

mkdir -p "$tmp/bin" "$tmp/nodocker" "$tmp/repo/.github"
cat >"$tmp/bin/docker" <<FAKE
#!/usr/bin/env sh
printf '%s\n' "\$*" >"$tmp/args"
exit "\${FAKE_DOCKER_EXIT:-0}"
FAKE
chmod +x "$tmp/bin/docker"

image="koalaman/shellcheck:v0.0.0@sha256:$(printf '%064d' 1)"
cd "$tmp/repo"
git init -q
echo "FROM $image" >.github/Dockerfile
git add -A
git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm pin

PATH="$tmp/bin:$PATH" "$script" shellcheck a.sh >"$tmp/log" 2>&1 || fail "the run failed: $(cat "$tmp/log")"
grep -Fq -- "-v $tmp/repo:$tmp/repo " "$tmp/args" || fail "the tree is not mounted: $(cat "$tmp/args")"
grep -Eq -- "$image a.sh\$" "$tmp/args" || fail "the pinned image did not get the arguments: $(cat "$tmp/args")"

# The container's exit code is the hook's: a linter that fails must fail it.
status=0
FAKE_DOCKER_EXIT=3 PATH="$tmp/bin:$PATH" "$script" shellcheck a.sh >"$tmp/log" 2>&1 || status=$?
[ "$status" -eq 3 ] || fail "the linter's exit code did not reach the hook: got $status"

# git names the tree by its real path, so from a symlinked checkout the container
# has to start there too, or the linter sees an empty directory and passes.
ln -s "$tmp/repo" "$tmp/link"
cd "$tmp/link"
PATH="$tmp/bin:$PATH" "$script" shellcheck a.sh >"$tmp/log" 2>&1 || fail "the run failed from a symlinked checkout: $(cat "$tmp/log")"
grep -Fq -- "-w $tmp/repo " "$tmp/args" || fail "a symlinked checkout does not start in the mounted tree: $(cat "$tmp/args")"
cd "$tmp/repo"

git worktree add -q "$tmp/linked" -b linked
cd "$tmp/linked"
PATH="$tmp/bin:$PATH" "$script" shellcheck a.sh >"$tmp/log" 2>&1 || fail "the run failed in a linked worktree: $(cat "$tmp/log")"
grep -Fq -- "-v $tmp/repo/.git:$tmp/repo/.git " "$tmp/args" || fail "a linked worktree's git data is not mounted: $(cat "$tmp/args")"
GIT_INDEX_FILE="$tmp/index" PATH="$tmp/bin:$PATH" "$script" shellcheck a.sh >"$tmp/log" 2>&1 || fail "the run failed under a hook: $(cat "$tmp/log")"
grep -Fq -- '-e GIT_INDEX_FILE ' "$tmp/args" || fail "a hook's index is not passed on"

echo "FROM rhysd/actionlint:v0.0.0@sha256:$(printf '%064d' 2)" >.github/Dockerfile.a
PATH="$tmp/bin:$PATH" "$script" actionlint >"$tmp/log" 2>&1 || fail "actionlint did not run: $(cat "$tmp/log")"
grep -Eq -- "rhysd/actionlint:v0.0.0@sha256:0+2\$" "$tmp/args" || fail "actionlint is not run from its pin: $(cat "$tmp/args")"

# Go tools get cache directories made as the caller first (Docker would create
# them as root) and mounted with the env vars the toolchain reads, and a tool
# whose image has no entrypoint is handed its own command.
echo "FROM golang:0.0.0-bookworm@sha256:$(printf '%064d' 3)" >.github/Dockerfile.b
echo "FROM golangci/golangci-lint:v0.0.0@sha256:$(printf '%064d' 4)" >.github/Dockerfile.c
echo "FROM hadolint/hadolint:v0.0.0@sha256:$(printf '%064d' 5)" >.github/Dockerfile.d
XDG_CACHE_HOME="$tmp/home/.cache" PATH="$tmp/bin:$PATH" "$script" go go test ./... >"$tmp/log" 2>&1 || fail "go did not run: $(cat "$tmp/log")"
grep -Eq -- "golang:0.0.0-bookworm@sha256:0+3 go test ./...\$" "$tmp/args" || fail "go is not run from its pin: $(cat "$tmp/args")"
grep -Fq -- "-v $tmp/home/.cache/go-build-docker:/gocache" "$tmp/args" || fail "the build cache is not mounted: $(cat "$tmp/args")"
grep -Fq -- "-e GOMODCACHE=/gomod" "$tmp/args" || fail "the module cache is not set: $(cat "$tmp/args")"
[ -d "$tmp/home/.cache/go-mod-docker" ] || fail "the module cache directory was not made first"
XDG_CACHE_HOME="$tmp/home/.cache" PATH="$tmp/bin:$PATH" "$script" golangci-lint golangci-lint run ./... >"$tmp/log" 2>&1 || fail "golangci-lint did not run: $(cat "$tmp/log")"
grep -Fq -- "-v $tmp/home/.cache/golangci-lint-docker:/lintcache" "$tmp/args" || fail "the lint cache is not mounted: $(cat "$tmp/args")"
grep -Eq -- "golangci-lint:v0.0.0@sha256:0+4 golangci-lint run ./...\$" "$tmp/args" || fail "golangci-lint is not run from its pin: $(cat "$tmp/args")"
PATH="$tmp/bin:$PATH" "$script" hadolint hadolint - >"$tmp/log" 2>&1 || fail "hadolint did not run: $(cat "$tmp/log")"
grep -Eq -- "hadolint/hadolint:v0.0.0@sha256:0+5 hadolint -\$" "$tmp/args" || fail "hadolint is not run from its pin: $(cat "$tmp/args")"
echo "FROM goreleaser/goreleaser:v0.0.0@sha256:$(printf '%064d' 6)" >.github/Dockerfile.e
PATH="$tmp/bin:$PATH" "$script" goreleaser check >"$tmp/log" 2>&1 || fail "goreleaser did not run: $(cat "$tmp/log")"
grep -Eq -- "goreleaser/goreleaser:v0.0.0@sha256:0+6 check\$" "$tmp/args" || fail "goreleaser is not run from its pin: $(cat "$tmp/args")"
grep -Fq -- ' -i ' "$tmp/args" || fail "stdin is not passed to the container: $(cat "$tmp/args")"

! PATH="$tmp/bin:$PATH" "$script" gitleaks >"$tmp/log" 2>&1 || fail "passed with no image pinned"
grep -Fq 'no gitleaks image pinned' "$tmp/log" || fail "the missing pin is not named: $(cat "$tmp/log")"

for t in sh dirname git; do ln -s "$(command -v "$t")" "$tmp/nodocker/$t"; done
! PATH="$tmp/nodocker" "$script" shellcheck >"$tmp/log" 2>&1 || fail "passed without docker"
grep -Fq 'docker is not on PATH' "$tmp/log" || fail "missing docker is not named: $(cat "$tmp/log")"

exit "$failed"
