#!/usr/bin/env bash
#
# kit-templates_test.sh — tests for how the kit's scripts resolve their templates.
#
# speckit-specify, speckit-constitution, setup-plan.sh and setup-tasks.sh get a template from the resolver in
# .specify/scripts/bash/common.sh, and stop when it fails. The resolver needs Python 3 with PyYAML as soon as
# the kit holds the manifest of a preset, which a machine or a sandbox that runs the kit need not have
# (BCKLG-1067). So the kit holds none, and every template resolves to its file with no Python at all.
#
# Hermetic: the kit of template/ (or KIT_TEMPLATE) is copied to a fresh directory, and `python3`, `python` and
# `py` on PATH are stand-ins that fail, so no Python and no PyYAML of the host is used. No network.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
kit="${KIT_TEMPLATE:-$root/template}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset SPECIFY_INIT_DIR SPECIFY_FEATURE SPECIFY_FEATURE_DIRECTORY SPECKIT_PYTHON_EXECUTABLE SPECKIT_PYTHON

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

mkdir -p "$tmp/nopython" "$tmp/repo/specs/001-probe"
for p in python3 python py; do
  printf '#!/bin/sh\nexit 127\n' >"$tmp/nopython/$p"
  chmod +x "$tmp/nopython/$p"
done
cp -R "$kit/.specify" "$tmp/repo/.specify"
git -C "$tmp/repo" init -q
run() { (cd "$tmp/repo" && PATH="$tmp/nopython:$PATH" "$@") >"$tmp/out" 2>"$tmp/err"; }

echo "the kit's templates resolve with no Python"
manifests="$(cd "$kit" && find .specify -path '.specify/presets/*' -name preset.yml)"
[ -z "$manifests" ]
check "the kit holds no preset manifest" $? "$manifests"

count=0
for file in "$kit"/.specify/templates/*-template.md; do
  name="$(basename "$file" .md)"
  count=$((count + 1))
  run bash .specify/scripts/bash/resolve-template.sh "$name" && cmp -s "$tmp/out" "$file"
  check "$name resolves to its file" $? "$(cat "$tmp/err")"
done
[ "$count" -ge 5 ]
check "the spec, plan, tasks, checklist and constitution templates were tried" $? "found $count"

export SPECIFY_FEATURE_DIRECTORY=specs/001-probe
printf '# Spec\n' >"$tmp/repo/specs/001-probe/spec.md"
run bash .specify/scripts/bash/setup-plan.sh --json &&
  cmp -s "$tmp/repo/specs/001-probe/plan.md" <(sed "s/\[DATE\]/$(date +%Y-%m-%d)/g" "$kit/.specify/templates/plan-template.md")
check "setup-plan.sh writes plan.md from the plan template, dated today" $? "$(cat "$tmp/err")"
run bash .specify/scripts/bash/setup-tasks.sh --json && grep -q '"TASKS_TEMPLATE_CONTENT":".*# Tasks: \[FEATURE NAME\]' "$tmp/out"
check "setup-tasks.sh gives the tasks template" $? "$(
  cat "$tmp/err"
  head -c 300 "$tmp/out"
)"

echo "copier update leaves the rules a project wrote alone"
skipped="$(awk '/^_skip_if_exists:/ { on = 1; next } on && !/^  - / { exit } on { print $2 }' "$root/copier.yml")"
for own in AGENTS.md CLAUDE.md .ai-sdlc/verification.yaml .specify/memory/constitution.md .specify/memory/.constitution-template.json \
  lefthook.yml .githooks/pre-commit scripts/install-hooks.sh .github/workflows/format.yml; do
  grep -qxF -- "$own" <<<"$skipped"
  check "$own is in _skip_if_exists of copier.yml" $? "$skipped"
done

echo "linters and formatters run in the hook and in CI, not from AGENTS.md"
named="$(grep -nE '^ *# *(lint|format) ' "$root/copier.yml" "$root/template/AGENTS.md.jinja")"
[ -z "$named" ]
check "no stack names a linter or a formatter among the commands" $? "$named"
grep -qF 'lefthook run pre-commit --all-files' "$root/template/.github/workflows/format.yml.jinja"
check "the format workflow runs the jobs of the hook on every file" $? ""
for shared in .githooks/pre-commit scripts/install-hooks.sh; do
  cmp -s "$root/$shared" "$root/template/$shared" && [ -x "$root/template/$shared" ]
  check "$shared is the one this repository uses" $? ""
done

echo "clarify and checklist are in both skill sets"
for c in clarify checklist; do
  [ -f "$kit/.claude/skills/speckit-$c/SKILL.md" ] && [ -f "$kit/.agents/skills/speckit-$c/SKILL.md" ]
  check "speckit-$c is there for Claude Code and Codex" $? ""
done

echo "no skill names a model: the session that calls it, or the engine's node, does"
# A repository with no preset has no layer.
dirs=("$kit/.claude/skills" "$kit/.agents/skills")
[ -d "$root/layers" ] && dirs+=("$root/layers")
named=$(find "${dirs[@]}" -name SKILL.md -exec awk 'FNR == 1 { front = 0 } /^---$/ { front++; next } front == 1 && /^model:/ { print FILENAME }' {} +)
[ -z "$named" ]
check "no SKILL.md of the kit or a layer has a model line in its frontmatter" $? "$named"

# A GitHub expression `${{ … }}` of a template rendered by copier has to stand between {% raw %} and {% endraw %}: Jinja
# reads it as its own, and `copier copy` fails (BCKLG-1297). `{% endraw %}{{ … }}{% raw %}` stays Jinja.
bare=$(find "$kit" -name '*.jinja' -type f -exec awk '
  FNR == 1 { raw = 0 }
  {
    rest = $0
    while (match(rest, /\{%-? *(end)?raw *-?%\}|\$\{\{/)) {
      found = substr(rest, RSTART, RLENGTH)
      rest = substr(rest, RSTART + RLENGTH)
      if (found == "${{") { if (!raw) print FILENAME ":" FNR }
      else raw = (found !~ /endraw/)
    }
  }' {} +)
[ -z "$bare" ]
check "every GitHub expression of a .jinja template is between raw and endraw" $? "$bare"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
