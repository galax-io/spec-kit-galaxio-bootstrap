#!/usr/bin/env bash
# Install spec-kit extensions for a project.
#
# No preset: once a preset's manifest is under .specify/presets/, Spec Kit's template resolver needs
# Python with PyYAML, and specify, plan and tasks stop without it (scripts/kit-templates_test.sh).
#
# Native extensions (agent-context, bug, git) install by name from the catalog.
# Community ones live in a discovery-only catalog (install_allowed: false), so
# they install via --from <github-archive-url> and trigger an "Untrusted Source"
# confirmation, which this script auto-answers (running it = you authorizing it).
#
# Requires the `specify` CLI on PATH (https://github.com/github/spec-kit).
#
# Usage:
#   bash setup-speckit.sh            # additive: install what's missing, skip existing
#   bash setup-speckit.sh --force    # reinstall extensions over existing (DANGER:
#                                     # overwrites customized files)

set -euo pipefail

command -v specify >/dev/null 2>&1 || {
  echo "error: 'specify' CLI not found on PATH. Install spec-kit first." >&2
  exit 2
}

# The version the kit is built with (KIT_VERSION of scripts/build-speckit-kit.sh).
MIN_SPECKIT=1.4.7
have=$(specify version 2>/dev/null | sed -n 's/.*CLI Version[^0-9]*\([0-9][0-9.]*\).*/\1/p')
[[ -n "$have" && "$(printf '%s\n' "$MIN_SPECKIT" "$have" | sort -V | head -1)" == "$MIN_SPECKIT" ]] || {
  echo "error: spec-kit $MIN_SPECKIT or later is required (found ${have:-unknown}); run 'specify self upgrade'." >&2
  exit 2
}

FORCE_FLAG=""
[[ "${1:-}" == "--force" ]] && FORCE_FLAG="--force"

# Mirror all output to a log so failures can be inspected after the fact.
# Capture tee's PID and `wait` for it on exit — process-substitution is
# backgrounded, so without the trap the script can return before tee
# flushes its last buffered writes and its stdout can interleave with the
# caller's prompt after exit.
LOG="$(cd "$(dirname "$0")" && pwd)/speckit-install.log"
exec > >(tee "$LOG") 2>&1
TEE_PID=$!
trap 'exec >&- 2>&-; wait "$TEE_PID" 2>/dev/null || true' EXIT

# Extensions need a base spec-kit project (a .specify/ dir); without it
# `specify extension add` fails with "Not a spec-kit project". If the base is
# missing, lay it down first. Idempotent: skipped once .specify/ exists.
#   --integration claude   this template targets Claude Code (.claude/, CLAUDE.md)
#   --force                merge into the non-empty generated project, no prompt
#   --ignore-agent-tools   init writes command/skill files even if the claude CLI
#                          is absent (e.g. CI / copier post-gen)
# init is additive: it preserves .claude/settings.json, hooks, and AGENTS.md, and
# only appends a marker block to CLAUDE.md.
if [[ ! -d .specify ]]; then
  echo
  echo "==> Base spec-kit not found — running 'specify init'"
  specify init --here --integration claude --script sh --force --ignore-agent-tools
fi

# A single failed install must NOT abort the rest (set -e would otherwise kill the
# script on the first ✗). Collect failures and report them at the end instead.
FAILED=()

run_ext() { # id  <add-args...>
  local id="$1"
  shift
  local out rc=0
  # specify prompts "Untrusted Source — Continue? [y/N]" for external --from URLs.
  # Auto-answer y so the script is non-interactive.
  out=$(printf 'y\n' | specify extension add "$@" ${FORCE_FLAG} 2>&1) || rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "  ✓  $id"
  elif echo "$out" | grep -q "already installed"; then
    echo "  –  $id (already installed; --force to reinstall)"
  else
    echo "  ✗  $id"
    echo "$out" | sed 's/^/      /'
    FAILED+=("$id")
  fi
}

gh_zip() { echo "https://github.com/$1/archive/refs/tags/$2.zip"; }

echo
echo "==> Native extensions (catalog by name)"
run_ext agent-context agent-context
run_ext bug bug
run_ext git git

echo
echo "==> Community extensions (--from github archive)"
run_ext worktrees worktrees --from "$(gh_zip dango85/spec-kit-worktree-parallel v1.3.2)"
run_ext harness harness --from "$(gh_zip formin/spec-kit-harness v1.0.0)"
# spectest + changelog: the original Quratulain-bilal v1.0.0 extensions are broken
# (manifests fail `specify`'s validator, and commands read the spec from
# .specify/spec.md instead of specs/<feature>/spec.md). We maintain fixed copies in
# our own forks — these forks are the canonical source for this template, not a
# temporary patch. Pinned tags below; bump when re-tagging a fork.
#   https://github.com/jigarkhwar/spec-kit-spectest   (tag v1.1.0)
#   https://github.com/jigarkhwar/spec-kit-changelog  (tag v1.2.0)
run_ext spectest spectest --from "$(gh_zip jigarkhwar/spec-kit-spectest v1.1.0)"
run_ext changelog changelog --from "$(gh_zip jigarkhwar/spec-kit-changelog v1.2.0)"
# tdd: official release archive (v2.0.1, MIT) — ships commands and templates without repo web/docs bloat.
run_ext tdd tdd --from "https://github.com/d0whc3r/spec-kit-tdd/releases/download/v2.0.1/tdd-2.0.1.zip"

echo
echo "==> Integrations (Claude Code default, Codex alongside)"
# Spec Kit writes extension skills into the default integration only
# (.claude/skills for Claude Code, .agents/skills for Codex). Each integration
# takes a turn as the default so both get every skill, and Claude Code ends as
# the default.
run_integration() { # label  <integration-args...>
  local label="$1"
  shift
  local out rc=0
  out=$(specify integration "$@" 2>&1) || rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "  ✓  $label"
  else
    echo "  ✗  $label"
    echo "$out" | sed 's/^/      /'
    FAILED+=("$label")
  fi
}
grep -q '"codex"' .specify/integration.json 2>/dev/null ||
  run_integration "codex installed" install codex --script sh
run_integration "codex skills" use codex
run_integration "claude skills (default)" use claude

echo
echo "==> Disable mandatory tdd before_implement hook in .specify/extensions.yml"
# Workflow runs speckit-tdd-run as its own agent node before speckit-implement (BCKLG-1161);
# keep tdd's before_implement hook disabled so implement does not run tdd-run a second time.
EXT_YML=".specify/extensions.yml"
if [[ -f "$EXT_YML" ]]; then
  ext_tmp="$(mktemp "$EXT_YML.XXXXXX")"
  if awk '
    /^  before_implement:/ { in_bi = 1; in_tdd = 0; print; next }
    in_bi && (/^  [a-zA-Z0-9_-]+:/ || /^[a-zA-Z]/) {
      if (in_tdd && !saw_enabled) print "    enabled: false"
      in_bi = 0; in_tdd = 0
    }
    in_bi && /^  - extension: tdd$/ {
      in_tdd = 1; saw_enabled = 0; print; next
    }
    in_bi && in_tdd && /^  - / {
      if (!saw_enabled) print "    enabled: false"
      in_tdd = 0
    }
    in_bi && in_tdd && /^    enabled:/ {
      print "    enabled: false"
      saw_enabled = 1
      next
    }
    { print }
    END {
      if (in_bi && in_tdd && !saw_enabled) print "    enabled: false"
    }
  ' "$EXT_YML" >"$ext_tmp" && mv -f "$ext_tmp" "$EXT_YML"; then
    if awk '
      /^  before_implement:/ { in_bi = 1; in_tdd = 0; next }
      in_bi && (/^  [a-zA-Z0-9_-]+:/ || /^[a-zA-Z]/) { in_bi = 0; in_tdd = 0 }
      in_bi && /^  - extension: tdd$/ { in_tdd = 1; next }
      in_bi && in_tdd && /^  - / { in_tdd = 0 }
      in_bi && in_tdd && /^    enabled: false$/ { ok = 1 }
      END { exit(ok ? 0 : 1) }
    ' "$EXT_YML"; then
      echo "  ✓  tdd before_implement hook disabled"
    else
      echo "  ✗  tdd before_implement hook not found or still enabled in $EXT_YML"
      FAILED+=("disable tdd before_implement")
    fi
  else
    rm -f "$ext_tmp"
    echo "  ✗  failed to update $EXT_YML"
    FAILED+=("disable tdd before_implement")
  fi
else
  echo "  ✗  $EXT_YML not found"
  FAILED+=("disable tdd before_implement")
fi

echo
echo "==> Hooks off in an automated run (SPECKIT_HOOKS=off)"
# TEMPORARY: removed by galax-io/galaxio-sdlc-backlog#1043, once the repository is prepared for an
# autonomous run another way.
# The kit is the same in every repository, and a person runs its git, worktree and agent-context hooks by
# hand. An automated run sets SPECKIT_HOOKS=off in its environment (the engine's sandbox adapter, in
# galaxio-sdlc-workflow): it keeps its own branch, commits and working copy, so every script a hook runs
# then changes nothing and exits 0. Unset, the scripts are as the extensions ship them. The guard is the
# first statement after the shebang; re-running is idempotent. The PowerShell scripts are left as they
# ship: three open with a script-level param() block, before which no statement may stand, and an
# automated run uses the sh scripts (the kit is installed with --script sh).
BASH_HOOKS=(git/scripts/bash/create-new-feature-branch.sh git/scripts/bash/auto-commit.sh
  git/scripts/bash/initialize-repo.sh worktrees/scripts/bash/create-worktree.sh
  agent-context/scripts/bash/update-agent-context.sh)
SKIP_TEXT='skipped: SPECKIT_HOOKS=off, the automated run keeps its own branch, commits and working copy'
GUARD_FAILED=()
guard_hook() { # file  guard-line: the guard is line 2, a guard of an earlier run is replaced
  local file=".specify/extensions/$1" tmp
  [[ -f "$file" ]] || {
    echo "  ✗  $1 not found"
    GUARD_FAILED+=("guard $1")
    return 0
  }
  [[ "$(sed -n 2p "$file")" == "$2" ]] && return 0
  tmp="$(mktemp "$file.XXXXXX")"
  # cp -p first, so the script keeps its mode; ENVIRON, so awk reads the guard without escapes.
  if cp -p "$file" "$tmp" &&
    GUARD="$2" awk 'NR == 1 { print; print ENVIRON["GUARD"]; next } NR == 2 && /SPECKIT_HOOKS/ { next } { print }' "$file" >"$tmp" &&
    mv -f "$tmp" "$file"; then
    return 0
  fi
  rm -f "$tmp"
  echo "  ✗  $1: the guard was not written"
  GUARD_FAILED+=("guard $1")
}
for hook in "${BASH_HOOKS[@]}"; do
  guard_hook "$hook" "if [ \"\${SPECKIT_HOOKS:-}\" = off ]; then echo '$SKIP_TEXT'; exit 0; fi"
done
# The worktree command runs its script by "$(dirname "$0")/../scripts/…", which no shell of an agent
# resolves: the model then makes the worktree itself, by the command's fallback, past the guard. The
# script is named by its path in the repository instead.
for doc in .specify/extensions/worktrees/commands/speckit.worktrees.create.md \
  .claude/skills/speckit-worktrees-create/SKILL.md .agents/skills/speckit-worktrees-create/SKILL.md; do
  [[ -f "$doc" ]] || {
    echo "  ✗  $doc not found"
    GUARD_FAILED+=("path $doc")
    continue
  }
  sed 's#bash "$(dirname "$0")/../scripts/bash/create-worktree.sh"#bash .specify/extensions/worktrees/scripts/bash/create-worktree.sh#' "$doc" >"$doc.new" &&
    cat "$doc.new" >"$doc" && rm -f "$doc.new"
  grep -q 'bash \.specify/extensions/worktrees/scripts/bash/create-worktree\.sh' "$doc" ||
    {
      echo "  ✗  $doc: the script's path was not set"
      GUARD_FAILED+=("path $doc")
    }
done
if [[ ${#GUARD_FAILED[@]} -eq 0 ]]; then
  echo "  ✓  ${#BASH_HOOKS[@]} hook scripts guarded; the worktree command runs its script by its path"
else
  FAILED+=("${GUARD_FAILED[@]}")
fi

echo
if [[ ${#FAILED[@]} -gt 0 ]]; then
  echo "Done with FAILURES: ${FAILED[*]}"
  exit 1
fi
echo "Done."
