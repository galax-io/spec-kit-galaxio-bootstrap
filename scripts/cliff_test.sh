#!/usr/bin/env bash
#
# cliff_test.sh — the release notes of this repository are of the one shape the template stamps (BCKLG-1297).
#
# Every repository of the organization gets the same notes from one cliff.toml; this repository gets its own from
# the template it ships, with only its name and its address in them. So the cliff.toml of the root is the
# rendering of template/cliff.toml.jinja for this repository, and a change of the shape lands in both.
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

grep -q 'Delivered tasks' "$root/cliff.toml"
check 'it lists the delivered tasks' $? 'no "Delivered tasks" block'

grep -q "github.com/galax-io/$repo/pull/" "$root/cliff.toml"
check 'it links pull requests of this repository' $? "no link to galax-io/$repo/pull"

! grep -q '{{ org_repo\|{% raw %}\|{% endraw %}' "$root/cliff.toml"
check 'it holds no marker of the template' $? 'a {{ org_repo }} or {% raw %} is left in it'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
