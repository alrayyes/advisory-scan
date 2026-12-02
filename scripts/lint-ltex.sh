#!/usr/bin/env sh
# Grammar, spelling, the phonetic article. Fails the build - mechanics have
# a right answer, unlike Vale's style tier.
#
# Runs ghcr.io/alrayyes/ltex-cli-plus from the image .github/ltex/Dockerfile
# pins, the same one in the pre-push hook as in CI. A machine needs Docker and
# nothing else. Where ltex-cli-plus is already on PATH, as inside its own image,
# it runs as it is.
set -eu

cd "$(dirname "$0")/.."

if command -v ltex-cli-plus >/dev/null 2>&1; then
  run_ltex() { ltex-cli-plus "$@"; }
elif command -v docker >/dev/null 2>&1; then
  image=$(grep -oE -m 1 'ghcr\.io/alrayyes/ltex-cli-plus:[^[:space:]]+@sha256:[0-9a-f]{64}' .github/ltex/Dockerfile) || true
  if [ -z "$image" ]; then
    echo "no ltex-cli-plus image in .github/ltex/Dockerfile" >&2
    exit 1
  fi
  run_ltex() {
    docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work:ro" -w /work --entrypoint /usr/local/bin/ltex-cli-plus "$image" "$@"
  }
else
  echo "lint-ltex needs docker, or ltex-cli-plus on PATH" >&2
  exit 1
fi

# ltex-cli-plus exits 3 when it finds something, not 1. Testing for a
# specific code would pass a failing document, so this tests for non-zero.
run_ltex --client-configuration=.ltex.json README.md CONTRIBUTING.md SECURITY.md
