#!/usr/bin/env bash
#
# protect.sh — the security settings of a repository that GitHub does not give it by itself.
# Run `scripts/protect.sh --help` for full usage.

set -euo pipefail

usage() {
  cat <<'USAGE'
protect.sh — turn on the security settings of a repository that no file of the template can carry.

  main           a ruleset: the default branch is neither deleted nor rewritten, and a change comes
                 through a pull request. No approval is required; an organization admin may bypass it.
  release tags   a ruleset: a tag v* is neither deleted nor moved.
  Dependabot     alerts and security updates.

A ruleset that exists is kept as it is; one that names no branch or tag is an error, because it
protects nothing. Rulesets of a private repository need a paid plan: without it they are skipped.
Running it twice changes nothing. Secret scanning and CodeQL come from the security configuration
of the organization.

Usage: scripts/protect.sh [--dry-run] <owner/repo>     # needs gh, jq and admin rights
Exit: 0 done | 1 a setting is missing or refused | 2 usage error.
USAGE
}

DRY=0
REPO=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --help | -h)
      usage
      exit 0
      ;;
    *)
      [ -z "$REPO" ] && [[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || {
        echo "error: unexpected argument '$1'" >&2
        usage >&2
        exit 2
      }
      REPO="$1"
      ;;
  esac
  shift
done
[ -n "$REPO" ] || {
  echo "error: name the repository, owner/repo" >&2
  usage >&2
  exit 2
}

rc=0
[ "$DRY" = 0 ] || echo "dry run: nothing is changed"

ensure_ruleset() { # name, body without the name
  local id covers
  id="$(jq -r --arg name "$1" '[.[] | select(.name == $name)][0].id // empty' <<<"$existing")"
  if [ -n "$id" ]; then
    covers="$(gh api "repos/$REPO/rulesets/$id" | jq '.conditions.ref_name.include | length')"
    if [ "$covers" = 0 ]; then
      echo "error: the ruleset '$1' names no branch or tag, so it protects nothing" >&2
      rc=1
    else
      echo "kept: $1"
    fi
    return 0
  fi
  if [ "$DRY" = 0 ]; then
    jq -n --arg name "$1" --argjson body "$2" '{name: $name, enforcement: "active"} + $body' |
      gh api -X POST "repos/$REPO/rulesets" --input - --silent || {
      rc=1
      return 0
    }
  fi
  echo "added: $1"
}

turn_on() { # path, what it is
  if [ "$DRY" = 1 ] || gh api -X PUT "repos/$REPO/$1" --silent; then echo "on: $2"; else rc=1; fi
}

main='{
  "target": "branch",
  "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}},
  "bypass_actors": [{"actor_id": null, "actor_type": "OrganizationAdmin", "bypass_mode": "always"}],
  "rules": [{"type": "deletion"}, {"type": "non_fast_forward"}, {"type": "pull_request", "parameters": {
    "required_approving_review_count": 0, "dismiss_stale_reviews_on_push": false, "require_code_owner_review": false,
    "require_last_push_approval": false, "required_review_thread_resolution": false,
    "allowed_merge_methods": ["squash", "rebase"]}}]
}'
tags='{
  "target": "tag",
  "conditions": {"ref_name": {"include": ["refs/tags/v*"], "exclude": []}},
  "rules": [{"type": "deletion"}, {"type": "update"}]
}'

if existing="$(gh api "repos/$REPO/rulesets" 2>&1)"; then
  ensure_ruleset main "$main"
  ensure_ruleset 'release tags' "$tags"
elif grep -q 'HTTP 403' <<<"$existing" && grep -qi 'upgrade' <<<"$existing"; then
  echo "skipped: rulesets (a private repository needs a paid plan)"
else
  echo "error: the rulesets of $REPO cannot be read: $existing" >&2
  rc=1
fi
turn_on vulnerability-alerts 'Dependabot alerts'
turn_on automated-security-fixes 'Dependabot security updates'

exit "$rc"
