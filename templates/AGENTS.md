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

A change is done when the tests above pass and the jobs of `lefthook.yml`, the formatters and linters, find nothing; run them by hand where the hook does not run. The `# release-check` lines are what the release checks besides: run one when the change touches what it checks.

## Structure

{{STRUCTURE}}

## Architecture

{{ARCHITECTURE}}

## Test Model

{{TEST_MODEL}}

## Boundaries

**Always:** preserve backward compat for published public APIs and any downstream consumers. `{{DEP_MANIFEST}}` = dependency truth, `.github/workflows/` = CI/release truth.

**Ask first**, when the task or its spec does not already say so: a new or upgraded dependency, a breaking change of a published API or a serialized format, a change of how a release is built or published, a licence change. Others depend on these, and a published version cannot be taken back. With no one to answer, leave that part undone and say so in the answer.

## Release

The maintainer releases from `galax-io/galaxio-sdlc-backlog`, in one of two ways:

- `scripts/release-build.sh <milestone>` — the release of a business milestone: the next minor `vX.Y.0`; it starts
  `release-build.yml` here with `prepare` (cuts `release/X.Y.0` from `main`, runs the checks) and then `publish`
  (the tag and the GitHub Release);
- `scripts/release.sh {{REPO}} [vX.Y.Z]` — this repository alone; a patch is tagged on `release/X.Y.0` after a cherry-pick.

What a release publishes: {{PUBLISH_MECHANISM}}; its notes come from {{RELEASE_NOTES_TOOL}}.
