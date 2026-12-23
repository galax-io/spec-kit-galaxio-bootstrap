#!/usr/bin/env bash
#
# commit-msg-wiring_test.sh — the commit subject check is wired in: the commit-msg hook hands the message file to
# lefthook, and lefthook.yml of this repository and of a new project runs the check on it. The check itself is
# tested by template/scripts/check-commit-msg_test.sh. Hermetic: reads files only.

set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass=0
fail=0
holds() {
  if grep -qF -- "$2" "$root/$1"; then
    printf '  ✓ %s holds: %s\n' "$1" "$2"
    pass=$((pass + 1))
  else
    printf '  ✗ %s holds: %s\n' "$1" "$2"
    fail=$((fail + 1))
  fi
}

# shellcheck disable=SC2016 # the text searched for is literal
for hook in .githooks/commit-msg template/.githooks/commit-msg; do
  holds "$hook" 'lefthook run commit-msg --no-auto-install "$@"'
done
holds lefthook.yml 'run: bash template/scripts/check-commit-msg.sh {1}'
holds template/lefthook.yml.jinja 'run: bash scripts/check-commit-msg.sh {1}'

echo
echo "commit-msg-wiring: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
