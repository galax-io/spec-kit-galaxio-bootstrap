#!/usr/bin/env bash
#
# tdd-kit_test.sh — checks that the generated Spec Kit kit includes d0whc3r/spec-kit-tdd
# for both Claude Code and Codex, and disables its before_implement hook in extensions.yml.
#
# Hermetic: reads only template/ (or KIT_TEMPLATE). No CLI, no network.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
kit="${KIT_TEMPLATE:-$root/template}"

pass=0
fail=0
ok() {
  printf '  ✓ %s\n' "$1"
  pass=$((pass + 1))
}
bad() {
  printf '  ✗ %s\n     %s\n' "$1" "$2"
  fail=$((fail + 1))
}
check() { if [ "$2" -eq 0 ]; then ok "$1"; else bad "$1" "$3"; fi; }

echo "tdd skills exist in both Claude Code and Codex directories"
for skill in speckit-tdd-setup speckit-tdd-plan speckit-tdd-run speckit-tdd-verify; do
  [ -f "$kit/.claude/skills/$skill/SKILL.md" ] && [ -f "$kit/.agents/skills/$skill/SKILL.md" ]
  check "$skill/SKILL.md is installed for Claude Code and Codex" $? "missing in .claude/skills or .agents/skills"
done

echo "tdd extension manifest and templates exist"
[ -f "$kit/.specify/extensions/tdd/extension.yml" ]
check "tdd extension.yml exists" $? "missing $kit/.specify/extensions/tdd/extension.yml"
[ -f "$kit/.specify/extensions/tdd/templates/tdd-stack-profile.md" ]
check "tdd-stack-profile.md exists" $? "missing tdd-stack-profile.md"

echo "tdd before_implement hook is disabled while other tdd hooks remain present"
ext="$kit/.specify/extensions.yml"
[ -f "$ext" ]
check "extensions.yml exists" $? "missing $ext"

awk '
  /^  before_implement:/ { in_bi = 1; in_tdd = 0; next }
  in_bi && (/^  [a-zA-Z0-9_-]+:/ || /^[a-zA-Z]/) { in_bi = 0; in_tdd = 0 }
  in_bi && /^  - extension: tdd$/ { in_tdd = 1; next }
  in_bi && in_tdd && /^  - / { in_tdd = 0 }
  in_bi && in_tdd && /^    enabled: false$/ { ok = 1 }
  END { exit(ok ? 0 : 1) }
' "$ext"
check "hooks.before_implement has enabled: false for tdd" $? "expected enabled: false under hooks.before_implement for extension tdd"

for hook in after_tasks after_implement; do
  awk -v h="$hook" '
    $0 ~ "^  " h ":" { in_h = 1; next }
    in_h && (/^  [a-zA-Z0-9_-]+:/ || /^[a-zA-Z]/) { in_h = 0 }
    in_h && /^  - extension: tdd$/ { ok = 1 }
    END { exit(ok ? 0 : 1) }
  ' "$ext"
  check "hooks.$hook registers extension tdd" $? "missing extension tdd under hooks.$hook"
done

echo
echo "tdd-kit: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
