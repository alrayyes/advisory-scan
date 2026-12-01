#!/usr/bin/env sh
# Style: house voice, weasel words, corporate speak, the cliches proselint
# knows. Advice, not a gate - Vale only fails on error-severity alerts
# (MinAlertLevel in .vale.ini), which is why this script's own exit code is
# the real signal and nothing here downgrades it.
#
# With file arguments (the pre-commit hook passes the staged list) it lints
# only those. With none it lints the whole set. scripts/vale.sh runs Vale from
# its pinned image, so nothing is downloaded or synced.
set -eu

cd "$(dirname "$0")/.."

if [ "$#" -eq 0 ]; then
  set -- README.md CONTRIBUTING.md SECURITY.md
fi

exec ./scripts/vale.sh "$@"
