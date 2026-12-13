#!/usr/bin/env bash
#
# protect_test.sh — tests for scripts/protect.sh.
#
# Hermetic: a stub `gh` on PATH answers the reads from files and records every write.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/protect.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

pass=0
fail=0
check() { # description, command...
  local description=$1
  shift
  if "$@"; then
    printf '  ✓ %s\n' "$description"
    pass=$((pass + 1))
  else
    printf '  ✗ %s\n     out: %s\n     writes: %s\n' "$description" "$out" "$(cat "$tmp/writes")"
    fail=$((fail + 1))
  fi
}
says() { grep -qF -- "$1" <<<"$out"; }
wrote() { grep -qE -- "$1" "$tmp/writes"; }
wrote_nothing() { [ ! -s "$tmp/writes" ]; }
exits() { [ "$rc" = "$1" ]; }
body() { jq -e "$2" "$tmp/body.$1" >/dev/null; }

mkdir -p "$tmp/bin"
cat >"$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
# stub: gh api [-X METHOD] <path> [--input -] [--silent] [--paginate]
method=GET path="" input=0
shift
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method=$2; shift ;;
    --input) input=1; shift ;;
    -*) ;;
    *) path=$1 ;;
  esac
  shift
done
if [ "$method" = GET ]; then
  case "$path" in
    */rulesets) [ ! -e "$STUB/no-rulesets" ] || { echo 'gh: Upgrade to GitHub Pro or make this repository public (HTTP 403)' >&2; exit 1; }
      [ ! -e "$STUB/broken" ] || { echo 'gh: Bad Gateway (HTTP 502)' >&2; exit 1; }
      cat "$STUB/rulesets" ;;
    */rulesets/*) cat "$STUB/ruleset.${path##*/}" ;;
  esac
  exit
fi
echo "$method $path" >>"$STUB/writes"
[ ! -e "$STUB/refuse" ] || { echo 'gh: Not Found (HTTP 404)' >&2; exit 1; }
if [ "$input" = 1 ]; then
  cat >"$STUB/last"
  cp "$STUB/last" "$STUB/body.$(jq -r .target "$STUB/last")"
fi
STUB
chmod +x "$tmp/bin/gh"

setup() { # rulesets as JSON
  rm -f "$tmp"/body.* "$tmp"/ruleset.* "$tmp/no-rulesets" "$tmp/broken" "$tmp/refuse"
  : >"$tmp/writes"
  printf '%s\n' "$1" >"$tmp/rulesets"
}
run() {
  out="$(STUB="$tmp" PATH="$tmp/bin:$PATH" bash "$script" "$@" 2>&1)"
  rc=$?
}

echo "a repository without rules"
setup '[]'
run galax-io/new
check 'succeeds' exits 0
check 'adds the rules of the branch and of the tags' [ "$(grep -c '^POST repos/galax-io/new/rulesets$' "$tmp/writes")" = 2 ]
check 'main is the default branch, whatever its name' body branch '.conditions.ref_name.include == ["~DEFAULT_BRANCH"]'
check 'main is neither deleted nor rewritten, and changes come through a pull request' body branch '[.rules[].type] == ["deletion","non_fast_forward","pull_request"]'
check 'a pull request needs no approval: one maintainer cannot approve their own' body branch '.rules[2].parameters.required_approving_review_count == 0'
check 'a version tag is neither deleted nor moved' body tag '([.rules[].type] == ["deletion","update"]) and (.conditions.ref_name.include == ["refs/tags/v*"])'
check 'both are active' body branch '.enforcement == "active"'
check 'turns on the Dependabot alerts' wrote '^PUT repos/galax-io/new/vulnerability-alerts$'
check 'turns on the Dependabot security updates' wrote '^PUT repos/galax-io/new/automated-security-fixes$'

echo "a repository that has the rules"
setup '[{"id":1,"name":"main"},{"id":2,"name":"release tags"}]'
echo '{"conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"]}}}' >"$tmp/ruleset.1"
echo '{"conditions":{"ref_name":{"include":["refs/tags/v*"]}}}' >"$tmp/ruleset.2"
run galax-io/old
check 'succeeds' exits 0
check 'changes neither' [ "$(grep -c rulesets "$tmp/writes")" = 0 ]
check 'says so' says 'kept: main'

echo "a rule that covers nothing"
setup '[{"id":1,"name":"main"},{"id":2,"name":"release tags"}]'
echo '{"conditions":{"ref_name":{"include":[]}}}' >"$tmp/ruleset.1"
echo '{"conditions":{"ref_name":{"include":["refs/tags/v*"]}}}' >"$tmp/ruleset.2"
run galax-io/cli
check 'fails' exits 1
check 'names it' says "error: the ruleset 'main' names no branch or tag, so it protects nothing"

echo "a private repository on the free plan"
setup '[]'
touch "$tmp/no-rulesets"
run galax-io/private
check 'succeeds' exits 0
check 'says there are no rules' says 'skipped: rulesets'
check 'still turns on the Dependabot alerts' wrote 'vulnerability-alerts$'

echo "failures"
setup '[]'
touch "$tmp/broken"
run galax-io/new
check 'another error of the read is not taken for the plan' exits 1
setup '[]'
touch "$tmp/refuse"
run galax-io/new
check 'a refused write fails the run' exits 1

echo "arguments"
setup '[]'
run --dry-run galax-io/new
check 'a dry run writes nothing' wrote_nothing
check 'a dry run says what it would add' says 'added: main'
run
check 'no repository is a usage error' exits 2
run new
check 'a name without the owner is a usage error' exits 2

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
