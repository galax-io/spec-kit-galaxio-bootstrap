#!/usr/bin/env bash
#
# release-phase_test.sh — tests for scripts/release-phase.sh (BCKLG-1038, trunk-based), the logic of
# the phases `prepare` and `publish` of .github/workflows/release-build.yml.
#
# Hermetic: a bare repository stands for `origin`, a clone for the runner's checkout, and a stub `gh` for
# the GitHub Release. Real `git` runs. What is under test is the promise of the phases: all work is on
# `main`; `prepare` of vX.Y.0 cuts release/X.Y.0 from `main`, of a patch vX.Y.Z needs that branch, never
# moves a branch, checks its head and marks it green; `publish` tags only that green head, makes the
# GitHub Release, keeps the branch and never touches `main`; a second run makes nothing new; a patch is a
# fix of `main` cherry-picked onto the branch.
#
# The script is run in the clone as: release-phase.sh <phase> --release <id> --version vX.Y.Z [--result <file>];
# the checks of the repository are the command in $RELEASE_CHECKS, or, when it is empty, the lines of
# AGENTS.md the cases of BCKLG-1089 write.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/release-phase.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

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
check() { # a check passes only when the script exists: a negative assertion proves nothing without it
  if [ -f "$script" ] && [ "$2" -eq 0 ]; then ok "$1"; else bad "$1" "${3:-}"; fi
}

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.test
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

bin="$tmp/bin"
mkdir -p "$bin"
printf '#!/usr/bin/env bash\necho "gh $*" >> "$GH_LOG"\n' >"$bin/gh"
chmod +x "$bin/gh"

n=0
new_repo() { # sets $origin and $work: main has one commit, file a.txt
  n=$((n + 1))
  origin="$tmp/origin$n.git"
  work="$tmp/work$n"
  export GH_LOG="$tmp/gh$n.log"
  : >"$GH_LOG"
  git init -q --bare -b main "$origin"
  git clone -q "$origin" "$work" 2>/dev/null
  (cd "$work" && git checkout -q -b main && printf 'one\n' >a.txt && git add a.txt && git commit -q -m "chore: init" && git push -q origin main)
}
g() { git -C "$work" "$@"; }
commit_on() { # branch, file, content, subject — a commit on a branch of origin, through the clone
  (cd "$work" && git fetch -q origin && { git checkout -q "$1" 2>/dev/null || git checkout -q -b "$1" "origin/$1"; } && git reset -q --hard "origin/$1" && printf '%s\n' "$3" >"$2" && git add "$2" && git commit -q -m "$4" && git push -q origin "$1")
}
tag_main() { (cd "$work" && git checkout -q main && git pull -q origin main && git tag "$1" && git push -q origin "$1"); }
main_commit() { (cd "$work" && git checkout -q main && git pull -q origin main && printf '%s\n' "$2" >"$1" && git add "$1" && git commit -q -m "$3" && git push -q origin main); }
phase() { # phase, then the arguments; sets $out and $rc; the checks are $CHECKS (default: true)
  local p="$1"
  shift
  out="$(
    cd "$work" && git checkout -q main 2>/dev/null
    PATH="$bin:$PATH" RELEASE_CHECKS="${CHECKS-true}" bash "$script" "$p" --result "$work/../result$n.json" "$@" 2>&1
  )"
  rc=$?
}
result() { jq -r "$1" "$tmp/result$n.json" 2>/dev/null; }
ref() { git --git-dir="$origin" rev-parse -q --verify "$1" 2>/dev/null || echo none; }
has_ref() { git --git-dir="$origin" rev-parse -q --verify "$1" >/dev/null 2>&1; }
log_of() { git --git-dir="$origin" log --format=%s "$1" 2>/dev/null; }
CHECKS=true

echo "release-phase.sh"

# the input is checked before anything is written (release ^[a-z0-9.]+$, version ^v[0-9]+\.[0-9]+\.[0-9]+$)
new_repo
phase prepare --release 'M1 x' --version v1.3.0
check "a release id with capitals and a space is refused, nothing is made" "$([ "$rc" -ne 0 ] && [ "$(git --git-dir="$origin" branch --list 'release/*' | wc -l | tr -d ' ')" -eq 0 ] && echo 0 || echo 1)" "rc=$rc out=$out"
phase prepare --release 'm1;touch-x' --version v1.3.0
check "a release id with a shell character is refused" "$([ "$rc" -ne 0 ] && [ ! -e "$work/touch-x" ] && echo 0 || echo 1)" "rc=$rc out=$out"
phase prepare --release m1
check "prepare without a version is refused" "$([ "$rc" -eq 2 ] && echo 0 || echo 1)" "rc=$rc out=$out"
phase prepare --release m1 --version 'v1.3.0 x'
check "a version with a space is refused" "$([ "$rc" -eq 2 ] && echo 0 || echo 1)" "rc=$rc out=$out"
phase prepare --release m1 --version v1.3
check "a version that is not vX.Y.Z is refused" "$([ "$rc" -eq 2 ] && echo 0 || echo 1)" "rc=$rc out=$out"
phase open --release m1 --version v1.3.0
check "FR-005: there is no phase open" "$([ "$rc" -eq 2 ] && [ "$(git --git-dir="$origin" branch --list 'release/*' | wc -l | tr -d ' ')" -eq 0 ] && echo 0 || echo 1)" "rc=$rc out=$out"

# FR-002, FR-003 — prepare of vX.Y.0 cuts release/X.Y.0 from main, checks it, marks it; no tag, main unchanged
new_repo
tag_main v1.2.0
main_commit b.txt b "feat: b (#31)"
main_commit c.txt c "feat: c (#32)"
main_before="$(ref refs/heads/main)"
phase prepare --release m1 --version v1.3.0
check "FR-002: prepare cuts release/1.3.0 on origin" "$([ "$rc" -eq 0 ] && has_ref refs/heads/release/1.3.0 && echo 0 || echo 1)" "rc=$rc out=$out"
check "FR-002: the branch starts at main" "$([ "$(ref refs/heads/release/1.3.0)" = "$main_before" ] && echo 0 || echo 1)" ""
check "FR-003: the result is green and names the PRs after the last tag" "$([ "$(result .status)" = green ] && [ "$(result '.included | sort | join(",")')" = "31,32" ] && [ "$(result .branch)" = release/1.3.0 ] && echo 0 || echo 1)" "$(cat "$tmp/result$n.json" 2>&1)"
check "FR-003: prepare sets no tag and does not move main" "$([ "$(git --git-dir="$origin" tag | tr '\n' ' ')" = "v1.2.0 " ] && [ "$(ref refs/heads/main)" = "$main_before" ] && echo 0 || echo 1)" "$(git --git-dir="$origin" tag)"

# FR-002 — an existing branch is never moved: main went on after the cut
main_commit d.txt d "feat: d (#33)"
cut="$(ref refs/heads/release/1.3.0)"
phase prepare --release m1 --version v1.3.0
check "FR-002: a second prepare keeps the branch where it was cut" "$([ "$rc" -eq 0 ] && [ "$(ref refs/heads/release/1.3.0)" = "$cut" ] && echo 0 || echo 1)" "rc=$rc out=$out"

# FR-003 — red checks: the result is red, nothing is marked
new_repo
CHECKS='echo "FAILED unit" >&2; exit 1' phase prepare --release m1 --version v1.3.0
check "FR-003: red checks stop prepare" "$([ "$rc" -ne 0 ] && [ "$(result .status)" = red ] && ! has_ref refs/release-prepared/1.3.0 && echo 0 || echo 1)" "rc=$rc $(cat "$tmp/result$n.json" 2>&1)"

# FR-002 — a tagged version and a patch without its branch are refused
new_repo
tag_main v1.3.0
phase prepare --release m1 --version v1.3.0
check "FR-002: prepare of a version that is tagged already is refused, no branch is made" "$([ "$rc" -ne 0 ] && ! has_ref refs/heads/release/1.3.0 && echo 0 || echo 1)" "rc=$rc out=$out"
phase prepare --release m1 --version v1.4.1
check "FR-002: a patch whose release branch does not exist is refused, no branch is made" "$([ "$rc" -ne 0 ] && ! has_ref refs/heads/release/1.4.0 && echo 0 || echo 1)" "rc=$rc out=$out"

# FR-004 — publish only after a green prepare of the same head
new_repo
phase publish --release m1 --version v1.3.0
check "FR-004: publish with no prepare is refused, no tag" "$([ "$rc" -ne 0 ] && [ -z "$(git --git-dir="$origin" tag)" ] && echo 0 || echo 1)" "rc=$rc out=$out"
phase prepare --release m1 --version v1.3.0
commit_on release/1.3.0 e.txt e "fix: e (#34)"
phase publish --release m1 --version v1.3.0
check "FR-004: publish after the head moved past prepare is refused" "$([ "$rc" -ne 0 ] && [ -z "$(git --git-dir="$origin" tag)" ] && echo 0 || echo 1)" "rc=$rc out=$out"

# FR-004, SC-001 — publish tags the green head of the branch; main is not touched, the branch stays
new_repo
tag_main v1.2.0
main_commit b.txt b "feat: b (#31)"
phase prepare --release m1 --version v1.3.0
head="$(ref refs/heads/release/1.3.0)"
main_commit bot.txt bot "chore: bump (#40)"
main_before="$(ref refs/heads/main)"
phase publish --release m1 --version v1.3.0
check "FR-004: publish succeeds after a green prepare, though main moved on" "$([ "$rc" -eq 0 ] && [ "$(result .status)" = published ] && echo 0 || echo 1)" "rc=$rc out=$out"
check "SC-001: the tag stands on the head prepare checked" "$([ "$(ref 'refs/tags/v1.3.0^{commit}')" = "$head" ] && echo 0 || echo 1)" ""
check "SC-001: main is not touched by publish" "$([ "$(ref refs/heads/main)" = "$main_before" ] && echo 0 || echo 1)" ""
check "FR-004: the release branch stays, the mark is gone" "$(has_ref refs/heads/release/1.3.0 && ! has_ref refs/release-prepared/1.3.0 && echo 0 || echo 1)" ""
check "FR-004: a GitHub Release is made for the tag" "$(grep -q 'release create v1.3.0' "$GH_LOG" && echo 0 || echo 1)" "$(cat "$GH_LOG")"
releases_before="$(grep -c 'release create' "$GH_LOG")"
phase publish --release m1 --version v1.3.0
check "FR-004: a second publish changes no tag and makes no second release" "$([ "$rc" -eq 0 ] && [ "$(ref 'refs/tags/v1.3.0^{commit}')" = "$head" ] && [ "$(grep -c 'release create' "$GH_LOG")" = "$releases_before" ] && echo 0 || echo 1)" "rc=$rc out=$out"

# US3, SC-002 — a patch: the fix lands on main, is cherry-picked onto the branch and is tagged there
main_commit fix.txt fix "fix: crash (#60)"
fix="$(ref refs/heads/main)"
main_commit f.txt f "feat: next (#61)"
(cd "$work" && git fetch -q origin && git checkout -q -B release/1.3.0 origin/release/1.3.0 && git cherry-pick -x "$fix" >/dev/null && git push -q origin release/1.3.0)
main_before="$(ref refs/heads/main)"
phase prepare --release m1 --version v1.3.1
check "US3: prepare of the patch checks the branch and names the cherry-picked PR only" "$([ "$rc" -eq 0 ] && [ "$(result '.included | join(",")')" = "60" ] && echo 0 || echo 1)" "rc=$rc $(cat "$tmp/result$n.json" 2>&1)"
phase publish --release m1 --version v1.3.1
check "SC-002: the patch is tagged on the release branch" "$([ "$rc" -eq 0 ] && [ "$(ref 'refs/tags/v1.3.1^{commit}')" = "$(ref refs/heads/release/1.3.0)" ] && echo 0 || echo 1)" "rc=$rc out=$out"
check "SC-002: main gets no commit of the branch and is not touched" "$([ "$(ref refs/heads/main)" = "$main_before" ] && ! git --git-dir="$origin" merge-base --is-ancestor refs/heads/release/1.3.0 refs/heads/main && echo 0 || echo 1)" ""
check "SC-002: the feature after the fix is not in the patch" "$(! git --git-dir="$origin" log --format=%s refs/tags/v1.3.1 | grep -qF 'feat: next (#61)' && echo 0 || echo 1)" ""

# BCKLG-1089 — without RELEASE_CHECKS the checks are the repository's own, read from AGENTS.md; each line
# of them runs, other lines do not, and a repository that names none is red.
agents_on_main() { main_commit AGENTS.md "$(printf '## Commands\n\n```bash\n%b\n```\n' "$1")" "docs: commands (#70)"; }

new_repo
agents_on_main '# lint          echo lint >>ran\n# test    echo test >>ran\n# release-check echo extra-one >>ran\n# release-check echo extra-two >>ran\n# integration echo other >>ran'
CHECKS='' phase prepare --release m1 --version v1.3.0
check "BCKLG-1089: the lint, test and release-check lines of AGENTS.md all run, in file order, and no other" "$([ "$rc" -eq 0 ] && [ "$(tr '\n' ' ' <"$work/ran")" = "lint test extra-one extra-two " ] && echo 0 || echo 1)" "rc=$rc out=$out ran=$(cat "$work/ran" 2>&1)"

new_repo
agents_on_main '# test    true\n# release-check false'
CHECKS='' phase prepare --release m1 --version v1.3.0
check "BCKLG-1089: a red check read from AGENTS.md stops prepare and is named" "$([ "$rc" -ne 0 ] && [ "$(result .ci)" = "red: release-check" ] && ! has_ref refs/release-prepared/1.3.0 && echo 0 || echo 1)" "rc=$rc $(cat "$tmp/result$n.json" 2>&1)"

new_repo
agents_on_main '# verify  true\n# build/test true'
CHECKS='' phase prepare --release m1 --version v1.3.0
check "BCKLG-1089: AGENTS.md that names no check is red, the reason is said, nothing is marked" "$([ "$rc" -eq 1 ] && [ "$(result .status)" = red ] && grep -q 'no check' <<<"$out" && ! has_ref refs/release-prepared/1.3.0 && echo 0 || echo 1)" "rc=$rc out=$out $(cat "$tmp/result$n.json" 2>&1)"

new_repo
CHECKS='' phase prepare --release m1 --version v1.3.0
check "BCKLG-1089: a repository without AGENTS.md is red" "$([ "$rc" -eq 1 ] && [ "$(result .status)" = red ] && ! has_ref refs/release-prepared/1.3.0 && echo 0 || echo 1)" "rc=$rc out=$out"

# BCKLG-1090 — prepare in three phases, so that the job that runs the checks holds no token that writes:
# cut (writes the branch, runs nothing), check (runs the checks, never talks to origin), mark (writes the
# mark of the very head that was checked).
cut_head() { # runs cut of v1.3.0; sets $sha from what it hands to the next job
  : >"$tmp/output$n"
  CHECKS="echo ran >>$tmp/ran$n" GITHUB_OUTPUT="$tmp/output$n" phase cut --release m1 --version v1.3.0
  sha="$(sed -n 's/^head=//p' "$tmp/output$n")"
}
fresh_clone() { # the checkout of a later job: every branch and tag of origin, as it is now
  git -C "$work" fetch -q --prune --tags origin '+refs/heads/*:refs/remotes/origin/*'
}

new_repo
tag_main v1.2.0
main_commit b.txt b "feat: b (#31)"
cut_head
check "BCKLG-1090: cut makes the branch and hands its head to the next job" "$([ "$rc" -eq 0 ] && [ -n "$sha" ] && [ "$sha" = "$(ref refs/heads/release/1.3.0)" ] && echo 0 || echo 1)" "rc=$rc sha=$sha out=$out"
check "BCKLG-1090: cut runs no check and marks nothing" "$([ ! -e "$tmp/ran$n" ] && ! has_ref refs/release-prepared/1.3.0 && echo 0 || echo 1)" "$out"

fresh_clone
git -C "$work" remote set-url origin "$tmp/unreachable.git"
CHECKS="echo ran >>$tmp/ran$n" phase check --release m1 --version v1.3.0 --head "$sha"
check "BCKLG-1090: check runs the checks on that head without reaching origin" "$([ "$rc" -eq 0 ] && [ -s "$tmp/ran$n" ] && [ "$(g rev-parse HEAD)" = "$sha" ] && [ "$(result .status)" = checked ] && echo 0 || echo 1)" "rc=$rc out=$out"
check "BCKLG-1090: check marks nothing" "$(! has_ref refs/release-prepared/1.3.0 && echo 0 || echo 1)" ""
CHECKS=false phase check --release m1 --version v1.3.0 --head "$sha"
check "BCKLG-1090: a red check of the phase check is a red prepare" "$([ "$rc" -eq 1 ] && [ "$(result .status)" = red ] && [ "$(result .phase)" = prepare ] && echo 0 || echo 1)" "rc=$rc $(cat "$tmp/result$n.json" 2>&1)"
git -C "$work" remote set-url origin "$origin"

phase mark --release m1 --version v1.3.0 --head "$sha"
check "BCKLG-1090: mark marks the checked head, and the result is the green prepare the build reads" "$([ "$rc" -eq 0 ] && [ "$(ref refs/release-prepared/1.3.0)" = "$sha" ] && [ "$(result .status)" = green ] && [ "$(result .phase)" = prepare ] && [ "$(result '.included | join(",")')" = 31 ] && echo 0 || echo 1)" "rc=$rc $(cat "$tmp/result$n.json" 2>&1)"
phase publish --release m1 --version v1.3.0
check "BCKLG-1090: publish tags the head the three phases prepared" "$([ "$rc" -eq 0 ] && [ "$(ref 'refs/tags/v1.3.0^{commit}')" = "$sha" ] && echo 0 || echo 1)" "rc=$rc out=$out"

new_repo
cut_head
commit_on release/1.3.0 e.txt e "fix: e (#34)"
fresh_clone
CHECKS="echo ran >>$tmp/ran$n" phase check --release m1 --version v1.3.0 --head "$sha"
check "BCKLG-1090: check refuses a branch that moved after cut, and runs nothing" "$([ "$rc" -eq 1 ] && [ ! -e "$tmp/ran$n" ] && echo 0 || echo 1)" "rc=$rc out=$out"
phase mark --release m1 --version v1.3.0 --head "$sha"
check "BCKLG-1090: mark refuses a branch that moved after cut" "$([ "$rc" -eq 1 ] && ! has_ref refs/release-prepared/1.3.0 && echo 0 || echo 1)" "rc=$rc out=$out"
phase check --release m1 --version v1.3.0
check "BCKLG-1090: check without a head is wrong usage" "$([ "$rc" -eq 2 ] && echo 0 || echo 1)" "rc=$rc out=$out"
phase mark --release m1 --version v1.3.0 --head 'HEAD; touch x'
check "BCKLG-1090: a head that is not a commit hash is wrong usage" "$([ "$rc" -eq 2 ] && [ ! -e "$work/x" ] && echo 0 || echo 1)" "rc=$rc out=$out"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
