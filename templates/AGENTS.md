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

**Never:** write explanatory comments inside function, method, or test bodies (comments are strictly for package/declaration documentation and mandatory tool directives); when changing code that holds such a comment, remove it and rework the code it excuses.

## Release

The maintainer releases from `galax-io/galaxio-sdlc-backlog` (BCKLG-1297): `scripts/release-build.sh <milestone>` for the
release of a business milestone, the next minor `vX.Y.0`, or `scripts/release.sh {{REPO}} [vX.Y.Z]` for this repository alone;
a patch is tagged on `release/X.Y.0` after a cherry-pick. Both require the checks of CI green on the commit they tag and
then push the tag. The pushed `vX.Y.Z` tag starts `release.yml`: it refuses a tag that is not on `main` or `release/X.Y.0`
and makes the GitHub Release with git-cliff's notes. A tag starts the `release.yml` of the commit it names, so a
`release/X.Y.0` cut before this workflow had its tag trigger gets `release.yml` and `cliff.toml` cherry-picked first. A
publication that did not finish is started again by hand: `release.yml` with the existing tag.

What a release publishes: {{PUBLISH_MECHANISM}}; its notes come from {{RELEASE_NOTES_TOOL}}.
