#!/usr/bin/env bash
# Block personal data and AWS identifiers from entering this public repo.
#   privacy-check.sh            scan staged changes (pre-commit hook)
#   privacy-check.sh --history  scan all commits on the current branch
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

if [ "${1:-}" = "--history" ]; then
  gitleaks git --no-banner --redact --log-opts="HEAD" .
  content() { git log -p --format= HEAD; }
else
  gitleaks git --staged --no-banner --redact .
  content() { git diff --cached; }
fi

# Optional untracked list of private strings that generic rules cannot know.
# Read the whole diff first: 'grep -q' in a pipe can miss a match under pipefail.
if [ -s .privacy-terms ]; then
  diff="$(content)"
  terms="$(grep -v '^[[:space:]]*$' .privacy-terms)"
  if grep '^+' <<<"$diff" | grep -iF -e "$terms" >/dev/null; then
    echo "privacy-check: a string from .privacy-terms was found" >&2
    exit 1
  fi
fi
echo "privacy-check: clean"
