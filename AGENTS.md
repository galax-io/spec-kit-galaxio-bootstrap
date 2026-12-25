# spec-kit-galaxio-bootstrap — Agent Guide

Copier template every repository of galax-io is stamped from: the form of its `AGENTS.md` and constitution, the shared Spec Kit kit, the checks of both and the release workflow.

## Role

Maintainer of a stack-agnostic Copier project template. Prefer minimal, reversible changes; keep generated output stable across every stack; never edit the Spec Kit kit in `template/` by hand: `scripts/build-speckit-kit.sh` generates it.

The principles of this repository are in `.specify/memory/constitution.md`.

## Stack

Copier (Jinja2 templates) + bash. No compiled artifact: the deliverable is `template/`, rendered by `copier.yml`. Tooling: the `copier` CLI, `bash -n`, shfmt; the `specify` CLI at exactly `KIT_VERSION` to regenerate the kit.

## Commands

```bash
# hooks   scripts/install-hooks.sh once per clone (brew install lefthook shfmt); every commit runs lefthook.yml, CI checks the same
# test    rc=0; for t in .githooks/*_test.sh scripts/*_test.sh template/scripts/*_test.sh; do bash "$t" || rc=1; done; [ "$rc" = 0 ]
# smoke   copier copy --trust --pretend --defaults --vcs-ref=HEAD --data project_name=X --data org_repo=o/r . /tmp/out
# update  copier update --trust                    # run inside a generated project
# speckit scripts/build-speckit-kit.sh [--check]   # regenerate the kit in template/ (network); --check fails when it is stale
```

A change is done when the tests above pass and the jobs of `lefthook.yml`, the formatters and linters, find nothing; run them by hand where the hook does not run.

## Structure

- `copier.yml` — questions, stack-driven Jinja defaults, post-gen tasks
- `template/` — render root (`_subdirectory`); `.jinja` files, verbatim scripts and hooks, per-stack stubs
- `template/scripts/check-rules.sh` — the form of `AGENTS.md`, `CLAUDE.md` and the constitution; run by `template/.github/workflows/rules.yml`
- `template/scripts/check-speckit.sh` — compares a project's kit with the manifest
- `template/.github/workflows/release.yml` + `template/cliff.toml.jinja` + `template/scripts/release_workflow_test.sh` — a pushed tag makes the GitHub Release with git-cliff's notes (BCKLG-1297)
- `template/.github/workflows/secrets.yml` + `template/scripts/secrets_workflow_test.sh` — gitleaks on the commits of every pull request, the whole history on a run by hand (BCKLG-1303)
- `template/lefthook.yml.jinja` + `template/.github/workflows/format.yml.jinja` — the formatters and linters of a stack: named once, run by the hook and by CI
- `template/scripts/check-commit-msg.sh` + `check-commit-msg_test.sh` — a commit whose subject is not a Conventional Commit is refused (BCKLG-53); run by the commit-msg job of `lefthook.yml` through `.githooks/commit-msg`
- `setup-speckit.sh` — installs Spec Kit for Claude Code and Codex; run by `scripts/build-speckit-kit.sh`
- `scripts/build-speckit-kit.sh` — generates the kit in `template/` (`.claude/skills`, `.agents/skills`, `.specify/`)
- `scripts/adopt.sh` — brings the template into an existing repository without replacing its files
- `scripts/protect.sh` — the rulesets and Dependabot settings of a repository, which no file can carry
- `bootstrap.sh` + `templates/` + `hooks/` — the scaffold without Copier; `templates/AGENTS.md` says what `template/AGENTS.md.jinja` says, `hooks/` is byte-identical to `.githooks/`
- `README.md` — usage, the Spec Kit component table, gotchas

## Architecture

`copier.yml` defines the questions and Jinja defaults. The Spec Kit kit is generated once, here, and shipped in `template/`, so that every project holds the same skills; CI fails when `template/` is not what the pinned CLI generates. `.copier-answers.yml` of a project records its answers and the tag, so `copier update` merges later template changes with local edits; `AGENTS.md`, `CLAUDE.md` and the constitution of a project are never replaced.

## Test Model

Hermetic bash suites, one per script (`*_test.sh` next to it): fixtures and stand-ins on `PATH`, no network. `template/` is checked by rendering it on every stack with no stray `{{ }}`, by regenerating the kit (`--check`, network), and by a `copier update` round trip from the previous tag that keeps a repository's own edits.

## Boundaries

**Always:** preserve backward compat for stamped repositories: question names, shipped paths, the output of the shipped checks. `copier.yml` = the questions, `KIT_VERSION` = the Spec Kit version, `.github/workflows/` = CI/release truth.

**Ask first:** a new or upgraded Spec Kit, extension or preset; renaming or removing anything a repository receives; editing another repo; release/publish workflow changes.

**Never:** write explanatory comments inside function, method, or test bodies (comments are strictly for package/declaration documentation and mandatory tool directives); when changing code that holds such a comment, remove it and rework the code it excuses.

## Release

A pushed tag `vX.Y.Z` on `release/X.Y.0` or `main` starts `release.yml`, which makes the GitHub Release. The maintainer releases from `galax-io/galaxio-sdlc-backlog` with `scripts/release.sh spec-kit-galaxio-bootstrap [vX.Y.Z]`: it cuts `release/X.Y.0` from `main` and pushes the tag; a patch is tagged on that branch after a cherry-pick. A released tag reaches a repository with `copier update --trust`.
