#!/usr/bin/env bash
#
# adopt_test.sh — tests for scripts/adopt.sh.
#
# Hermetic: TEMPLATE_DIR points at a tiny fake template, and a stub `copier` on PATH
# renders the files the script asks it for. What is under test is the promise of
# adopt.sh: it brings the process into a repository that was not made from the
# template WITHOUT replacing anything the repository already has — a file that exists,
# AGENTS.md too, is kept byte for byte; missing hooks, the researcher agent and the check of
# the rules files are added, and running it twice changes nothing.

# shellcheck disable=SC2046
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/adopt.sh"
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
check() { # description, condition-exit-code, detail
  if [ "$2" -eq 0 ]; then ok "$1"; else bad "$1" "$3"; fi
}

# ---- the fake template and the stub copier -----------------------------------------
tpl="$tmp/template"
mkdir -p "$tpl/scripts" "$tpl/.claude/hooks" "$tpl/.githooks" "$tpl/.github/workflows"
printf '# {{ project_name }} — Agent Guide\n\n## Role\n\n{{ role }}\n' >"$tpl/AGENTS.md.jinja"
printf '# {{ project_name }}\n' >"$tpl/CLAUDE.md.jinja"
for f in .githooks/post-checkout .githooks/post-checkout_test.sh .githooks/commit-msg scripts/check-commit-msg.sh scripts/check-commit-msg_test.sh scripts/check-rules.sh scripts/check-rules_test.sh .github/workflows/rules.yml .github/workflows/workflow-lint.yml .github/workflows/trivy.yml; do
  printf '#!/usr/bin/env bash\n# template %s\n' "$f" >"$tpl/$f"
  chmod +x "$tpl/$f"
done

bin="$tmp/bin"
mkdir -p "$bin"
cat >"$bin/copier" <<'STUB'
#!/usr/bin/env bash
# stub: copier copy ... <src> <dest> — renders the repository's own files the way the template would
echo "copier $*" >> "${COPIER_LOG:?}"
dest="${*: -1}"
mkdir -p "$dest/.ai-sdlc"
printf '# rendered AGENTS.md\n' > "$dest/AGENTS.md"
printf '# rendered CLAUDE.md\n' > "$dest/CLAUDE.md"
printf 'image: rendered:1\n' > "$dest/.ai-sdlc/verification.yaml"
STUB
chmod +x "$bin/copier"

new_repo() { # name — an empty repository directory
  repo="$tmp/repo-$1"
  rm -rf "$repo"
  mkdir -p "$repo"
}
write() { # path, content — a file of the repository
  mkdir -p "$(dirname "$repo/$1")"
  printf '%s' "$2" >"$repo/$1"
}
run() { # adopt.sh arguments; sets $out and $rc
  : >"$tmp/copier.log"
  out="$(PATH="$bin:$PATH" TEMPLATE_DIR="$tpl" COPIER_LOG="$tmp/copier.log" bash "$script" "$@" 2>&1)"
  rc=$?
}
has() { grep -qF -- "$1" <<<"$out"; }
snapshot() { (cd "$repo" && find . -type f | sort | xargs shasum 2>/dev/null); }

echo "adopt.sh"

# 1. an existing AGENTS.md is the repository's own: kept byte for byte, whatever is in it
new_repo keep
own=$'# Mine\n\nProject-specific text.\n\n## Feature milestones (ALWAYS)\n\nOur edited version.\n\n## Commits & PRs\n\n- Our commit rule.\n'
write AGENTS.md "$own"
run "$repo"
check "keep: the run succeeds" $([ "$rc" -eq 0 ] && echo 0 || echo 1) "rc=$rc out=$out"
check "keep: AGENTS.md is not changed" $(cmp -s "$repo/AGENTS.md" <(printf '%s' "$own") && echo 0 || echo 1) "$(cat "$repo/AGENTS.md")"
check "keep: it says so" $(grep -qx 'kept: AGENTS.md' <<<"$out" && echo 0 || echo 1) "out=$out"
check "keep: CLAUDE.md is added next to it" $([ "$(cat "$repo/CLAUDE.md")" = '# rendered CLAUDE.md' ] && echo 0 || echo 1) "out=$out"

# 4. no AGENTS.md: it is rendered by copier, with the CLAUDE.md that goes with it
new_repo render
run "$repo" --org-repo galax-io/thing
check "render: AGENTS.md is created" $([ -f "$repo/AGENTS.md" ] && echo 0 || echo 1) "out=$out"
check "render: CLAUDE.md is created" $([ -f "$repo/CLAUDE.md" ] && echo 0 || echo 1) "out=$out"
check "render: copier is asked for the project name and the org repo" $(grep -q 'org_repo=galax-io/thing' "$tmp/copier.log" && grep -q 'project_name=thing' "$tmp/copier.log" && echo 0 || echo 1) "$(cat "$tmp/copier.log")"
check "render: it reports the added files" $(has 'added: AGENTS.md' && has 'added: CLAUDE.md' && echo 0 || echo 1) "out=$out"

# 5. no AGENTS.md but a CLAUDE.md with the project's own guidance: neither file is created or changed,
#    and the guidance is named, to be moved by hand
new_repo claude-guidance
guidance=$'# Project\n\nOur own guidance.\n'
write CLAUDE.md "$guidance"
run "$repo"
check "claude-guidance: the guidance is untouched" $(cmp -s "$repo/CLAUDE.md" <(printf '%s' "$guidance") && echo 0 || echo 1) "$(cat "$repo/CLAUDE.md")"
check "claude-guidance: no AGENTS.md is created" $([ ! -e "$repo/AGENTS.md" ] && echo 0 || echo 1) "out=$out"
check "claude-guidance: it says to move the guidance" $(has 'note: CLAUDE.md holds the rules of this repository' && echo 0 || echo 1) "out=$out"

# 5b. a CLAUDE.md that only points at AGENTS.md is no guidance: AGENTS.md is rendered
new_repo claude-pointer
write CLAUDE.md $'# CLAUDE.md\n\n@AGENTS.md\n'
run "$repo"
check "claude-pointer: AGENTS.md is rendered" $([ -f "$repo/AGENTS.md" ] && echo 0 || echo 1) "out=$out"
check "claude-pointer: the pointer is kept as it is" $([ "$(cat "$repo/CLAUDE.md")" = $'# CLAUDE.md\n\n@AGENTS.md' ] && echo 0 || echo 1) "$(cat "$repo/CLAUDE.md")"

# 5c. the project tagline reaches copier
new_repo tagline
run --tagline "Does the thing" "$repo"
check "tagline: copier is given the project tagline" $(grep -q 'project_tagline=Does the thing' "$tmp/copier.log" && echo 0 || echo 1) "$(cat "$tmp/copier.log")"

# 6. process files that are missing are added, executable; the answers file is never created
new_repo files
write AGENTS.md $'# Mine\n'
run "$repo"
check "files: no linkage gate is added (BCKLG-1030)" $([ ! -e "$repo/scripts/check-linkage.sh" ] && [ ! -e "$repo/.claude/hooks/linkage-guard.sh" ] && [ ! -e "$repo/.githooks/pre-push" ] && [ ! -e "$repo/.github/workflows/linkage.yml" ] && echo 0 || echo 1) "out=$out"
check "files: the post-checkout hook and its test are added" $([ -x "$repo/.githooks/post-checkout" ] && [ -f "$repo/.githooks/post-checkout_test.sh" ] && echo 0 || echo 1) "out=$out"
check "files: the commit-msg hook, its check and the test are added" $([ -x "$repo/.githooks/commit-msg" ] && [ -f "$repo/scripts/check-commit-msg.sh" ] && [ -f "$repo/scripts/check-commit-msg_test.sh" ] && echo 0 || echo 1) "out=$out"
check "files: the check of the rules files, its test and its workflow are added" $([ -x "$repo/scripts/check-rules.sh" ] && [ -f "$repo/scripts/check-rules_test.sh" ] && [ -f "$repo/.github/workflows/rules.yml" ] && echo 0 || echo 1) "out=$out"
check "files: workflow-lint.yml is added" $([ -f "$repo/.github/workflows/workflow-lint.yml" ] && has 'added: .github/workflows/workflow-lint.yml' && echo 0 || echo 1) "out=$out"
check "files: trivy.yml is added" $([ -f "$repo/.github/workflows/trivy.yml" ] && has 'added: .github/workflows/trivy.yml' && echo 0 || echo 1) "out=$out"
check "files: no .copier-answers.yml is created" $([ ! -e "$repo/.copier-answers.yml" ] && echo 0 || echo 1) "out=$out"
check "files: the added files are reported" $(has 'added: .githooks/post-checkout' && echo 0 || echo 1) "out=$out"

# 6b. .ai-sdlc/verification.yaml is the repository's own: rendered when it is missing, never replaced
new_repo commands
write AGENTS.md $'# Mine\n'
run "$repo"
check "commands: a missing .ai-sdlc/verification.yaml is added from the template" $([ "$(cat "$repo/.ai-sdlc/verification.yaml" 2>&1)" = 'image: rendered:1' ] && has 'added: .ai-sdlc/verification.yaml' && echo 0 || echo 1) "out=$out"
new_repo commands-own
write AGENTS.md $'# Mine\n'
write .ai-sdlc/verification.yaml $'image: mine:1\n'
run "$repo"
check "commands: the one a repository has is kept, and it says so" $([ "$(cat "$repo/.ai-sdlc/verification.yaml")" = 'image: mine:1' ] && has 'kept: .ai-sdlc/verification.yaml' && echo 0 || echo 1) "out=$out"

# 7. a file that exists and differs is kept byte for byte and named as different
new_repo differs
write AGENTS.md $'# Mine\n'
write .githooks/post-checkout $'#!/usr/bin/env bash\n# my own, ahead of the template\n'
run "$repo"
check "differs: the file is untouched" $([ "$(cat "$repo/.githooks/post-checkout")" = $'#!/usr/bin/env bash\n# my own, ahead of the template' ] && echo 0 || echo 1) "$(cat "$repo/.githooks/post-checkout")"
check "differs: it is reported as kept and different" $(has 'kept: .githooks/post-checkout (differs from the template)' && echo 0 || echo 1) "out=$out"

# 7c. a hook's test belongs to the hook: next to a post-checkout that differs from the template,
#     the template's post-checkout_test.sh is not added
new_repo test-follows-hook
write AGENTS.md $'# Mine\n'
write .githooks/post-checkout $'#!/usr/bin/env bash\n# my own post-checkout\n'
run "$repo"
check "test-follows-hook: the template's test is not added next to a different hook" $([ ! -e "$repo/.githooks/post-checkout_test.sh" ] && echo 0 || echo 1) "out=$out"
check "test-follows-hook: it says why" $(has 'skipped: .githooks/post-checkout_test.sh (its script differs from the template)' && echo 0 || echo 1) "out=$out"

new_repo test-follows-same
write AGENTS.md $'# Mine\n'
mkdir -p "$repo/.githooks"
cp "$tpl/.githooks/post-checkout" "$repo/.githooks/post-checkout"
run "$repo"
check "test-follows-same: next to an identical hook the test is added" $([ -f "$repo/.githooks/post-checkout_test.sh" ] && echo 0 || echo 1) "out=$out"
new_repo test-own
write AGENTS.md $'# Mine\n'
write .githooks/post-checkout $'#!/usr/bin/env bash\n# my own\n'
write .githooks/post-checkout_test.sh $'#!/usr/bin/env bash\n# my own test\n'
run "$repo"
check "test-own: a test the repository has is kept, whatever the hook" $([ "$(cat "$repo/.githooks/post-checkout_test.sh")" = $'#!/usr/bin/env bash\n# my own test' ] && has 'kept: .githooks/post-checkout_test.sh (differs from the template)' && echo 0 || echo 1) "out=$out"

# 8. a file identical to the template is reported as the same
new_repo same
write AGENTS.md $'# Mine\n'
mkdir -p "$repo/.githooks"
cp "$tpl/.githooks/post-checkout" "$repo/.githooks/post-checkout"
run "$repo"
check "same: an identical file is reported as the same" $(has 'kept: .githooks/post-checkout (same as the template)' && echo 0 || echo 1) "out=$out"

# 9. --dry-run reports and writes nothing
new_repo dry
write AGENTS.md $'# Mine\n'
before=$(snapshot)
run --dry-run "$repo"
check "dry-run: nothing is written" $([ "$(snapshot)" = "$before" ] && echo 0 || echo 1) "$(snapshot)"
check "dry-run: it still reports what it would do" $(has 'added: .githooks/post-checkout' && has 'added: scripts/check-rules.sh' && echo 0 || echo 1) "out=$out"
check "dry-run: it says it is a dry run" $(has 'dry run' && echo 0 || echo 1) "out=$out"

# 10. a second run changes nothing
new_repo twice
write AGENTS.md $'# Mine\n'
run "$repo"
before=$(snapshot)
run "$repo"
check "twice: the second run changes no file" $([ "$(snapshot)" = "$before" ] && echo 0 || echo 1) "$(diff <(echo "$before") <(snapshot))"
check "twice: it adds nothing" $(! has 'added:' && echo 0 || echo 1) "out=$out"

# 11. usage errors
run
check "usage: no argument fails with 2" $([ "$rc" -eq 2 ] && echo 0 || echo 1) "rc=$rc out=$out"
run "$tmp/does-not-exist"
check "usage: a missing directory fails with 2" $([ "$rc" -eq 2 ] && echo 0 || echo 1) "rc=$rc out=$out"
run --help
check "usage: --help exits 0 and shows usage" $([ "$rc" -eq 0 ] && has 'Usage:' && echo 0 || echo 1) "rc=$rc out=$out"
new_repo no-template
out="$(PATH="$bin:$PATH" TEMPLATE_DIR="$tmp/nope" COPIER_LOG="$tmp/copier.log" bash "$script" "$repo" 2>&1)"
rc=$?
check "usage: a missing template directory fails with 2" $([ "$rc" -eq 2 ] && echo 0 || echo 1) "rc=$rc out=$out"

# ---- --refresh: bring hook and agent files up to the current template, but only those ----
# ---- that equal a released version of the template; a local variant is kept --------------
tpl2="$tmp/tpl2"
mkdir -p "$tpl2/template/scripts" "$tpl2/template/.claude/hooks" "$tpl2/template/.githooks" "$tpl2/template/.github/workflows"
(
  cd "$tpl2" && git init -q . && git config user.email t@t && git config user.name t
  mk() { # version label — the template at that version
    printf '# {{ project_name }}\n\nRole %s.\n' "$1" >template/AGENTS.md.jinja
    mkdir -p template/.claude/agents
    printf 'model: model-%s\neffort: high\n' "$1" >template/.claude/agents/deep-researcher.md
    printf '# {{ project_name }}\n' >template/CLAUDE.md.jinja
    mkdir -p template/.ai-sdlc
    printf 'image: template:%s\n' "$1" >template/.ai-sdlc/verification.yaml
    for f in .githooks/post-checkout .githooks/post-checkout_test.sh .githooks/commit-msg scripts/check-commit-msg.sh scripts/check-commit-msg_test.sh scripts/check-rules.sh scripts/check-rules_test.sh .github/workflows/rules.yml .github/workflows/workflow-lint.yml .github/workflows/trivy.yml; do
      printf '#!/usr/bin/env bash\n# %s %s\n' "$f" "$1" >"template/$f"
    done
  }
  mk one
  git add -A
  git commit -qm one
  git tag v0.1.0
  mk two
  git add -A
  git commit -qm two
  git tag v0.2.0
  mk three
  git add -A
  git commit -qm three
)
run2() { # adopt.sh arguments against the template that has history
  : >"$tmp/copier.log"
  out="$(PATH="$bin:$PATH" TEMPLATE_DIR="$tpl2/template" COPIER_LOG="$tmp/copier.log" bash "$script" "$@" 2>&1)"
  rc=$?
}

# The agent pins follow the same refresh contract as the hook files.
new_repo agents-missing
write AGENTS.md $'# Mine\n'
run2 "$repo"
check "agents: normal adoption adds the researcher agent" $(cmp -s "$repo/.claude/agents/deep-researcher.md" "$tpl2/template/.claude/agents/deep-researcher.md" && echo 0 || echo 1) "out=$out"
before=$(snapshot)
run2 "$repo"
check "agents: normal adoption is idempotent" $([ "$(snapshot)" = "$before" ] && echo 0 || echo 1) "out=$out"

new_repo refresh-agents
write AGENTS.md $'# {{ project_name }}\n\nRole one.\n'
write .claude/agents/deep-researcher.md $'model: model-one\neffort: high\n'
before=$(snapshot)
run2 --refresh --dry-run "$repo"
check "agents: dry-run preserves every file" $([ "$(snapshot)" = "$before" ] && echo 0 || echo 1) "out=$out"
check "agents: dry-run reports the agent update" $(has 'updated: .claude/agents/deep-researcher.md (was the template of v0.1.0)' && echo 0 || echo 1) "out=$out"
run2 --refresh "$repo"
check "agents: refresh updates the old agent pin" $(cmp -s "$repo/.claude/agents/deep-researcher.md" "$tpl2/template/.claude/agents/deep-researcher.md" && echo 0 || echo 1) "out=$out"
check "agents: refresh leaves AGENTS.md alone" $(grep -qx 'Role one.' "$repo/AGENTS.md" && grep -qx 'kept: AGENTS.md' <<<"$out" && echo 0 || echo 1) "$(cat "$repo/AGENTS.md")"
before=$(snapshot)
run2 --refresh "$repo"
check "agents: repeated refresh changes nothing" $([ "$(snapshot)" = "$before" ] && ! has 'updated:' && echo 0 || echo 1) "out=$out"

new_repo refresh-agents-local
write AGENTS.md $'# Mine\n'
write .claude/agents/deep-researcher.md $'model: our-local-model\neffort: low\n'
run2 --refresh "$repo"
check "agents: local agent pin is kept and reported" $([ "$(cat "$repo/.claude/agents/deep-researcher.md")" = $'model: our-local-model\neffort: low' ] && has 'kept: .claude/agents/deep-researcher.md (differs from every released template)' && echo 0 || echo 1) "out=$out"
gate_at() { # relative path, version label — the content a template of that version put there
  printf '#!/usr/bin/env bash\n# %s %s\n' "$1" "$2"
}

# R1. a hook file equal to an older released template is replaced, with the version named
new_repo refresh-old
write AGENTS.md $'# Mine\n'
write .githooks/post-checkout "$(gate_at .githooks/post-checkout one)"$'\n'
run2 --refresh "$repo"
check "refresh: a file equal to an old template is updated" $([ "$(cat "$repo/.githooks/post-checkout")" = "$(gate_at .githooks/post-checkout three)" ] && echo 0 || echo 1) "$(cat "$repo/.githooks/post-checkout")"
check "refresh: the report names the version it was" $(has 'updated: .githooks/post-checkout (was the template of v0.1.0)' && echo 0 || echo 1) "out=$out"

# R1b. workflow-lint.yml follows the same refresh contract as the other template files
new_repo refresh-workflow-lint
write AGENTS.md $'# Mine\n'
write .github/workflows/workflow-lint.yml "$(gate_at .github/workflows/workflow-lint.yml one)"$'\n'
run2 --refresh "$repo"
check "refresh: workflow-lint.yml equal to an old template is updated" $([ "$(cat "$repo/.github/workflows/workflow-lint.yml")" = "$(gate_at .github/workflows/workflow-lint.yml three)" ] && has 'updated: .github/workflows/workflow-lint.yml (was the template of v0.1.0)' && echo 0 || echo 1) "out=$out"

# R1c. trivy.yml follows the same refresh contract as the other template files
new_repo refresh-trivy
write AGENTS.md $'# Mine\n'
write .github/workflows/trivy.yml "$(gate_at .github/workflows/trivy.yml one)"$'\n'
run2 --refresh "$repo"
check "refresh: trivy.yml equal to an old template is updated" $([ "$(cat "$repo/.github/workflows/trivy.yml")" = "$(gate_at .github/workflows/trivy.yml three)" ] && has 'updated: .github/workflows/trivy.yml (was the template of v0.1.0)' && echo 0 || echo 1) "out=$out"

# R2. a hook file that equals no released template is kept
new_repo refresh-local
write AGENTS.md $'# Mine\n'
write .githooks/post-checkout $'#!/usr/bin/env bash\n# local variant\n'
run2 --refresh "$repo"
check "refresh: a local variant is kept" $([ "$(cat "$repo/.githooks/post-checkout")" = $'#!/usr/bin/env bash\n# local variant' ] && echo 0 || echo 1) "$(cat "$repo/.githooks/post-checkout")"
check "refresh: it is reported as a local variant" $(has 'kept: .githooks/post-checkout (differs from every released template)' && echo 0 || echo 1) "out=$out"

# R3. a file already equal to the current template is not touched
new_repo refresh-current
write AGENTS.md $'# Mine\n'
mkdir -p "$repo/.githooks"
cp "$tpl2/template/.githooks/post-checkout" "$repo/.githooks/post-checkout"
run2 --refresh "$repo"
check "refresh: a current file is reported as the same" $(has 'kept: .githooks/post-checkout (same as the template)' && echo 0 || echo 1) "out=$out"

# R3b. .ai-sdlc/verification.yaml is never refreshed, whatever is in it
new_repo refresh-commands
write AGENTS.md $'# Mine\n'
for own in 'image: mine:1' 'image: template:one'; do
  write .ai-sdlc/verification.yaml "$own"$'\n'
  run2 --refresh "$repo"
  check "commands: --refresh keeps the one a repository has, and it says so: $own" $([ "$(cat "$repo/.ai-sdlc/verification.yaml")" = "$own" ] && [ "$(grep -F .ai-sdlc/verification.yaml <<<"$out")" = 'kept: .ai-sdlc/verification.yaml' ] && echo 0 || echo 1) "out=$out"
done

# R4. without --refresh an old file is kept as before
new_repo refresh-off
write AGENTS.md $'# Mine\n'
write .githooks/post-checkout "$(gate_at .githooks/post-checkout one)"$'\n'
run2 "$repo"
check "refresh-off: no update without --refresh" $(has 'kept: .githooks/post-checkout (differs from the template)' && ! has 'updated:' && echo 0 || echo 1) "out=$out"

# R5. --dry-run with --refresh writes nothing
new_repo refresh-dry
write AGENTS.md $'# Mine\n'
write .githooks/post-checkout "$(gate_at .githooks/post-checkout one)"$'\n'
before=$(snapshot)
run2 --dry-run --refresh "$repo"
check "refresh-dry: nothing is written" $([ "$(snapshot)" = "$before" ] && echo 0 || echo 1) "$(diff <(echo "$before") <(snapshot))"
check "refresh-dry: it still reports the update" $(has 'updated: .githooks/post-checkout' && echo 0 || echo 1) "out=$out"

# R6. --refresh needs the template's history
new_repo refresh-nogit
write AGENTS.md $'# Mine\n'
run --refresh "$repo"
check "refresh-nogit: a template without history is refused" $([ "$rc" -eq 2 ] && has 'history' && echo 0 || echo 1) "rc=$rc out=$out"

# ---- --speckit: the Spec Kit kit of the template, byte for byte --------------------------
# A second fake template, with a kit: two skills, a script, the manifest, the constitution's
# starting point and the three files that go with the kit.
tplk="$tmp/template-kit"
rm -rf "$tplk"
cp -R "$tpl" "$tplk"
mkkit() { # path, content — a file of the fake kit
  mkdir -p "$(dirname "$tplk/$1")"
  printf '%s' "$2" >"$tplk/$1"
}
mkkit .claude/skills/speckit-plan/SKILL.md $'plan skill v2\n'
mkkit .agents/skills/speckit-plan/SKILL.md $'plan skill for codex v2\n'
mkkit .specify/scripts/bash/common.sh $'#!/bin/sh\necho common\n'
mkkit .specify/extensions.yml $'hooks: {}\n'
mkkit .specify/memory/constitution.md $'# [PROJECT_NAME] Constitution\n'
mkkit .specify/memory/.constitution-template.json $'{"source": "core"}\n'
chmod +x "$tplk/.specify/scripts/bash/common.sh"
(cd "$tplk" && shasum -a 256 .claude/skills/speckit-plan/SKILL.md .agents/skills/speckit-plan/SKILL.md \
  .specify/scripts/bash/common.sh .specify/extensions.yml >.specify/speckit-kit.sha256)
mkkit scripts/check-speckit.sh $'#!/usr/bin/env bash\n# check-speckit\n'
mkkit scripts/check-speckit_test.sh $'#!/usr/bin/env bash\n# check-speckit test\n'
mkkit .github/workflows/speckit.yml $'name: speckit\n'
run3() { # adopt.sh arguments against the template with a kit; sets $out and $rc
  out="$(PATH="$bin:$PATH" TEMPLATE_DIR="$tplk" COPIER_LOG="$tmp/copier.log" bash "$script" "$@" 2>&1)"
  rc=$?
}
kit_ok() { # the kit of $repo is the fake template's
  (cd "$repo" && shasum -a 256 -c .specify/speckit-kit.sha256 >/dev/null 2>&1)
}

# K1. a repository without Spec Kit gets the kit, the manifest, the check and its workflow
new_repo kit-fresh
write AGENTS.md $'# Mine\n'
run3 --speckit "$repo"
check "kit-fresh: the run succeeds" $([ "$rc" -eq 0 ] && echo 0 || echo 1) "rc=$rc out=$out"
check "kit-fresh: both skills are there" $([ -f "$repo/.claude/skills/speckit-plan/SKILL.md" ] && [ -f "$repo/.agents/skills/speckit-plan/SKILL.md" ] && echo 0 || echo 1) "out=$out"
check "kit-fresh: every file of the manifest matches it" $(kit_ok && echo 0 || echo 1) "out=$out"
check "kit-fresh: a script keeps its executable bit" $([ -x "$repo/.specify/scripts/bash/common.sh" ] && echo 0 || echo 1) "out=$out"
check "kit-fresh: the check, its test and its workflow come with the kit" $([ -f "$repo/scripts/check-speckit.sh" ] && [ -f "$repo/scripts/check-speckit_test.sh" ] && [ -f "$repo/.github/workflows/speckit.yml" ] && echo 0 || echo 1) "out=$out"
check "kit-fresh: the constitution starts from the template's" $(grep -qF 'Constitution' "$repo/.specify/memory/constitution.md" && [ -f "$repo/.specify/memory/.constitution-template.json" ] && echo 0 || echo 1) "out=$out"
check "kit-fresh: nothing else of the usual run happens" $([ ! -e "$repo/CLAUDE.md" ] && [ ! -e "$repo/scripts/check-linkage.sh" ] && [ "$(cat "$repo/AGENTS.md")" = '# Mine' ] && echo 0 || echo 1) "out=$out"
check "kit-fresh: it counts what it added" $(has 'kit: ' && has 'added' && echo 0 || echo 1) "out=$out"

# K2. a repository with another Spec Kit's files: replaced, extras and CLI state removed, own things kept
new_repo kit-old
write AGENTS.md $'# Mine\n'
write .claude/skills/speckit-plan/SKILL.md $'plan skill v1, edited here\n'
write .claude/skills/speckit-old/SKILL.md $'a skill the template no longer has\n'
write .claude/skills/galaxio-own/SKILL.md $'the repository own skill\n'
write .specify/scripts/bash/mine.sh $'#!/bin/sh\n'
write .specify/extensions/.registry $'{}\n'
write .specify/extensions/.cache/catalog.json $'{}\n'
write .specify/extensions/.backup/old.yml $'x\n'
write .specify/presets/.registry $'{}\n'
write .specify/integrations/claude.manifest.json $'{}\n'
write .specify/workflows/workflow-registry.json $'{}\n'
write .specify/feature.json $'{"feature_directory": "specs/001-x"}\n'
write .specify/memory/constitution.md $'# Our own constitution\n\nWritten here.\n'
write setup-speckit.sh $'#!/usr/bin/env bash\n'
run3 --speckit "$repo"
check "kit-old: the run succeeds" $([ "$rc" -eq 0 ] && echo 0 || echo 1) "rc=$rc out=$out"
check "kit-old: the edited skill is the template's again" $([ "$(cat "$repo/.claude/skills/speckit-plan/SKILL.md")" = 'plan skill v2' ] && has 'updated: .claude/skills/speckit-plan/SKILL.md' && echo 0 || echo 1) "out=$out"
check "kit-old: every file of the manifest matches it" $(kit_ok && echo 0 || echo 1) "out=$out"
check "kit-old: a skill and a script the template does not have are removed" $([ ! -e "$repo/.claude/skills/speckit-old" ] && [ ! -e "$repo/.specify/scripts/bash/mine.sh" ] && has 'removed: .claude/skills/speckit-old/SKILL.md' && echo 0 || echo 1) "out=$out"
check "kit-old: the CLI's state is removed" $([ ! -e "$repo/.specify/extensions/.registry" ] && [ ! -e "$repo/.specify/extensions/.cache" ] && [ ! -e "$repo/.specify/extensions/.backup" ] && [ ! -e "$repo/.specify/presets/.registry" ] && [ ! -e "$repo/.specify/integrations/claude.manifest.json" ] && [ ! -e "$repo/.specify/workflows/workflow-registry.json" ] && echo 0 || echo 1) "$(cd "$repo" && find .specify -type f | sort)"
check "kit-old: a skill that is not a speckit-* one is kept" $([ -f "$repo/.claude/skills/galaxio-own/SKILL.md" ] && echo 0 || echo 1) "out=$out"
check "kit-old: the constitution and feature.json are untouched" $([ "$(cat "$repo/.specify/memory/constitution.md")" = $'# Our own constitution\n\nWritten here.' ] && [ -f "$repo/.specify/feature.json" ] && echo 0 || echo 1) "out=$out"
check "kit-old: the constitution's marker is added when missing" $([ -f "$repo/.specify/memory/.constitution-template.json" ] && echo 0 || echo 1) "out=$out"
check "kit-old: setup-speckit.sh is reported as obsolete and left" $([ -f "$repo/setup-speckit.sh" ] && has 'setup-speckit.sh' && has 'obsolete' && echo 0 || echo 1) "out=$out"

# K2b. a script whose bytes are the template's but which lost its executable bit gets it back
chmod -x "$repo/.specify/scripts/bash/common.sh"
run3 --dry-run --speckit "$repo"
check "kit-mode: --dry-run names the script and leaves its mode" $([ ! -x "$repo/.specify/scripts/bash/common.sh" ] && has 'updated: .specify/scripts/bash/common.sh (now executable)' && echo 0 || echo 1) "out=$out"
run3 --speckit "$repo"
check "kit-mode: the script is executable again" $([ -x "$repo/.specify/scripts/bash/common.sh" ] && has 'updated: .specify/scripts/bash/common.sh (now executable)' && echo 0 || echo 1) "out=$out"
check "kit-mode: it counts one update and nothing else" $(has '0 added, 1 updated, 0 removed' && echo 0 || echo 1) "out=$out"

# K3. running it again changes nothing
before=$(snapshot)
run3 --speckit "$repo"
check "kit-again: nothing changes" $([ "$(snapshot)" = "$before" ] && echo 0 || echo 1) "$(diff <(echo "$before") <(snapshot))"
check "kit-again: it says so" $(has '0 added, 0 updated, 0 removed' && echo 0 || echo 1) "out=$out"

# K4. --dry-run writes nothing but says what it would do
new_repo kit-dry
write AGENTS.md $'# Mine\n'
write .claude/skills/speckit-plan/SKILL.md $'old\n'
write .claude/skills/speckit-old/SKILL.md $'old\n'
before=$(snapshot)
run3 --dry-run --speckit "$repo"
check "kit-dry: nothing is written" $([ "$(snapshot)" = "$before" ] && echo 0 || echo 1) "$(diff <(echo "$before") <(snapshot))"
check "kit-dry: it reports the update and the removal" $(has 'updated: .claude/skills/speckit-plan/SKILL.md' && has 'removed: .claude/skills/speckit-old/SKILL.md' && echo 0 || echo 1) "out=$out"

# K5. a template without a kit is refused
new_repo kit-none
write AGENTS.md $'# Mine\n'
run --speckit "$repo"
check "kit-none: a template without a manifest is refused" $([ "$rc" -eq 2 ] && has 'build-speckit-kit.sh' && echo 0 || echo 1) "rc=$rc out=$out"

# K6. without --speckit the kit is not touched
new_repo kit-off
write AGENTS.md $'# Mine\n'
write .claude/skills/speckit-plan/SKILL.md $'mine\n'
run3 "$repo"
check "kit-off: the usual run leaves the kit alone" $([ "$(cat "$repo/.claude/skills/speckit-plan/SKILL.md")" = 'mine' ] && [ ! -e "$repo/.specify/speckit-kit.sha256" ] && echo 0 || echo 1) "out=$out"

# K7. skills that are dangling symlinks (an extension's dev directory) are replaced by the files
new_repo kit-symlink
write AGENTS.md $'# Mine\n'
mkdir -p "$repo/.claude/skills/speckit-plan" "$repo/.claude/skills/speckit-link"
ln -s ../../../.specify/extensions/gone/SKILL.md "$repo/.claude/skills/speckit-plan/SKILL.md"
ln -s ../../../.specify/extensions/gone/SKILL.md "$repo/.claude/skills/speckit-link/SKILL.md"
run3 --speckit "$repo"
check "kit-symlink: the run succeeds" $([ "$rc" -eq 0 ] && echo 0 || echo 1) "rc=$rc out=$out"
check "kit-symlink: a dangling link is replaced by the template's file" $([ ! -L "$repo/.claude/skills/speckit-plan/SKILL.md" ] && [ "$(cat "$repo/.claude/skills/speckit-plan/SKILL.md")" = 'plan skill v2' ] && echo 0 || echo 1) "out=$out"
check "kit-symlink: a link the template does not have is removed" $([ ! -e "$repo/.claude/skills/speckit-link" ] && [ ! -L "$repo/.claude/skills/speckit-link/SKILL.md" ] && echo 0 || echo 1) "out=$out"
check "kit-symlink: every file of the manifest matches it" $(kit_ok && echo 0 || echo 1) "out=$out"

# K8. .gitignore: the lines the kit needs are added, once, and the rest of the file is kept
new_repo kit-ignore
write AGENTS.md $'# Mine\n'
write .gitignore $'target/\n__pycache__/\n.idea/\n'
run3 --speckit "$repo"
check "kit-ignore: the CLI's state and __pycache__ are ignored" $(grep -qxF '.specify/extensions/.registry' "$repo/.gitignore" && grep -qxF '.specify/integrations/*.manifest.json' "$repo/.gitignore" && echo 0 || echo 1) "$(cat "$repo/.gitignore")"
check "kit-ignore: a line that was there is not repeated and the others are kept" $([ "$(grep -cxF '__pycache__/' "$repo/.gitignore")" = 1 ] && grep -qxF 'target/' "$repo/.gitignore" && grep -qxF '.idea/' "$repo/.gitignore" && echo 0 || echo 1) "$(cat "$repo/.gitignore")"
before=$(snapshot)
run3 --speckit "$repo"
check "kit-ignore: a second run adds nothing" $([ "$(snapshot)" = "$before" ] && echo 0 || echo 1) "$(cat "$repo/.gitignore")"
new_repo kit-ignore-none
write AGENTS.md $'# Mine\n'
run3 --speckit "$repo"
check "kit-ignore: a repository without .gitignore gets one" $(grep -qxF '.specify/presets/.registry' "$repo/.gitignore" && echo 0 || echo 1) "out=$out"
new_repo kit-ignore-dry
write AGENTS.md $'# Mine\n'
run3 --dry-run --speckit "$repo"
check "kit-ignore: --dry-run writes no .gitignore" $([ ! -e "$repo/.gitignore" ] && has '.gitignore' && echo 0 || echo 1) "out=$out"

# K9. --overlay: a layer's skills go over the kit's, with their manifest; --speckit alone takes them away
lay="$tmp/layers/over"
rm -rf "$lay"
mkdir -p "$lay/.claude/skills/speckit-plan" "$lay/.agents/skills/speckit-plan" "$lay/.specify"
printf 'plan skill with a layer\n' >"$lay/.claude/skills/speckit-plan/SKILL.md"
printf 'plan skill for codex with a layer\n' >"$lay/.agents/skills/speckit-plan/SKILL.md"
(cd "$lay" && shasum -a 256 .agents/skills/speckit-plan/SKILL.md .claude/skills/speckit-plan/SKILL.md >.specify/speckit-overlay.sha256)
new_repo layer-fresh
write AGENTS.md $'# Mine\n'
run3 --speckit --overlay over "$repo"
check "layer: the run succeeds" $([ "$rc" -eq 0 ] && echo 0 || echo 1) "rc=$rc out=$out"
check "layer: the layer's skills are there, for both integrations" $([ "$(cat "$repo/.claude/skills/speckit-plan/SKILL.md")" = 'plan skill with a layer' ] && [ "$(cat "$repo/.agents/skills/speckit-plan/SKILL.md")" = 'plan skill for codex with a layer' ] && echo 0 || echo 1) "out=$out"
check "layer: the rest of the kit is the template's" $([ "$(cat "$repo/.specify/extensions.yml")" = 'hooks: {}' ] && echo 0 || echo 1) "out=$out"
check "layer: the overlay manifest is there" $(cmp -s "$lay/.specify/speckit-overlay.sha256" "$repo/.specify/speckit-overlay.sha256" && echo 0 || echo 1) "out=$out"
check "layer: a layer file is counted once, as added" $(grep -q '^kit: 11 added, 0 updated' <<<"$out" && echo 0 || echo 1) "out=$out"
before=$(snapshot)
run3 --speckit --overlay over "$repo"
check "layer: a second run changes nothing" $([ "$(snapshot)" = "$before" ] && grep -q '0 added, 0 updated, 0 removed' <<<"$out" && echo 0 || echo 1) "out=$out"
write .claude/skills/speckit-plan/SKILL.md $'edited here\n'
run3 --speckit --overlay over "$repo"
check "layer: an edited layer file is the layer's again" $([ "$(cat "$repo/.claude/skills/speckit-plan/SKILL.md")" = 'plan skill with a layer' ] && has 'updated: .claude/skills/speckit-plan/SKILL.md' && echo 0 || echo 1) "out=$out"
run3 --speckit "$repo"
check "layer: --speckit alone gives the kit back and removes the manifest" $([ "$(cat "$repo/.claude/skills/speckit-plan/SKILL.md")" = 'plan skill v2' ] && [ ! -e "$repo/.specify/speckit-overlay.sha256" ] && has 'removed: .specify/speckit-overlay.sha256' && echo 0 || echo 1) "out=$out"
new_repo layer-dry
write AGENTS.md $'# Mine\n'
run3 --dry-run --speckit --overlay over "$repo"
check "layer: --dry-run writes nothing" $([ ! -e "$repo/.specify" ] && [ ! -e "$repo/.claude" ] && echo 0 || echo 1) "out=$out"
run3 --overlay over "$repo"
check "layer: --overlay without --speckit is refused" $([ "$rc" -eq 2 ] && has 'goes with --speckit' && echo 0 || echo 1) "rc=$rc out=$out"
run3 --speckit --overlay nosuch "$repo"
check "layer: an unknown layer is refused" $([ "$rc" -eq 2 ] && has 'no layer' && echo 0 || echo 1) "rc=$rc out=$out"
mkdir -p "$tmp/layers/stray/.specify"
printf '%s  %s\n' "$(printf x | shasum -a 256 | cut -d' ' -f1)" .claude/skills/speckit-new/SKILL.md >"$tmp/layers/stray/.specify/speckit-overlay.sha256"
run3 --speckit --overlay stray "$repo"
check "layer: a layer that replaces a file the kit lacks is refused" $([ "$rc" -eq 2 ] && has 'does not have' && echo 0 || echo 1) "rc=$rc out=$out"
run3 --speckit --overlay .. "$repo"
check "layer: '..' is refused as a name" $([ "$rc" -eq 2 ] && has 'needs the name' && echo 0 || echo 1) "rc=$rc out=$out"
cp -R "$lay" "$tmp/layers/drift"
printf 'edited after the build\n' >"$tmp/layers/drift/.claude/skills/speckit-plan/SKILL.md"
run3 --speckit --overlay drift "$repo"
check "layer: a layer file that is not what its manifest lists is refused" $([ "$rc" -eq 2 ] && has 'not what the layer' && echo 0 || echo 1) "rc=$rc out=$out"
run3 --speckit --overlay '../x' "$repo"
check "layer: a name that is a path is refused" $([ "$rc" -eq 2 ] && echo 0 || echo 1) "rc=$rc out=$out"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
