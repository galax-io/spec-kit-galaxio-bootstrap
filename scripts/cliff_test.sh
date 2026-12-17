#!/usr/bin/env bash
#
# cliff_test.sh — this repository releases the way the template it ships does (BCKLG-1297).
#
# Every repository of the organization gets the same release from the template: a pushed tag runs release.yml, whose
# notes are git-cliff's, from one cliff.toml. This repository is released the same way, so its own cliff.toml is the
# rendering of template/cliff.toml.jinja with its name in it, and its own release.yml is template/.github/workflows/
# release.yml, byte for byte. A change of either lands in both, or this fails.
#
# Hermetic: no network, no git-cliff, no copier; the markers of the template are cut out with sed.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

repo="spec-kit-galaxio-bootstrap"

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

# The template with its raw markers cut out and the repository name put in: what copier renders for this repository.
sed -e 's/{% raw %}//g' -e 's/{% endraw %}//g' \
  -e "s/{{ org_repo.split('\/')\[-1\] }}/$repo/g" \
  "$root/template/cliff.toml.jinja" >"$tmp/rendered.toml"

echo "cliff.toml of the root"

if [ -f "$root/cliff.toml" ]; then
  ok 'the repository has a cliff.toml'
else
  bad 'the repository has a cliff.toml' "$root/cliff.toml is missing"
fi

diff -u "$tmp/rendered.toml" "$root/cliff.toml" >"$tmp/diff.txt" 2>&1
check 'it is the template rendered for this repository' $? "differs from template/cliff.toml.jinja:
$(head -20 "$tmp/diff.txt")"

! grep -qi 'galaxio-sdlc-backlog\|BCKLG\|Delivered tasks' "$root/cliff.toml"
check 'it names no task of the backlog' $? 'the notes would carry a task of the backlog'

grep -q "github.com/galax-io/$repo/pull/" "$root/cliff.toml"
check 'it links pull requests of this repository' $? "no link to galax-io/$repo/pull"

! grep -q '{{ org_repo\|{% raw %}\|{% endraw %}' "$root/cliff.toml"
check 'it holds no marker of the template' $? 'a {{ org_repo }} or {% raw %} is left in it'

echo "release.yml of the root"

if [ -f "$root/.github/workflows/release.yml" ]; then
  ok 'the repository has a release.yml'
else
  bad 'the repository has a release.yml' "$root/.github/workflows/release.yml is missing"
fi

diff -u "$root/template/.github/workflows/release.yml" "$root/.github/workflows/release.yml" >"$tmp/wf.txt" 2>&1
check 'it is the release.yml of the template' $? "differs from template/.github/workflows/release.yml:
$(head -20 "$tmp/wf.txt")"

! grep -q 'git-cliff .*--latest' "$root/.github/workflows/release.yml"
check 'the notes are those of the tag pushed, not of the newest by date' $? 'it takes the notes with --latest'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
