# {{PROJECT_NAME}} — Agent Guide

{{PROJECT_TAGLINE}}

## Role

{{ROLE}}

The principles of this repository are in `.specify/memory/constitution.md`.

## Stack

{{STACK}}

## Commands

```bash
{{COMMANDS}}
```

## Structure

{{STRUCTURE}}

## Architecture

{{ARCHITECTURE}}

## Test Model

{{TEST_MODEL}}

## Boundaries

**Always:** preserve backward compat for published public APIs and any downstream consumers. `{{DEP_MANIFEST}}` = dependency truth, `.github/workflows/` = CI/release truth.

**Ask first:** new deps or upgrades, changing public API signatures / observable behavior / serialized formats, editing another repo, release/publish workflow changes, a licence change.

## Release

The maintainer releases from `galax-io/galaxio-sdlc-backlog`, in one of two ways:

- `scripts/release-build.sh <milestone>` — the release of a business milestone: the next minor `vX.Y.0`; it starts
  `release-build.yml` here with `prepare` (cuts `release/X.Y.0` from `main`, runs the checks) and then `publish`
  (the tag and the GitHub Release);
- `scripts/release.sh {{REPO}} [vX.Y.Z]` — this repository alone; a patch is tagged on `release/X.Y.0` after a cherry-pick.

What a release publishes: {{PUBLISH_MECHANISM}}; its notes come from {{RELEASE_NOTES_TOOL}}.
