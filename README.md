# spec-kit-galaxio-bootstrap

Galaxio's working scratch template for spinning up a new project with our
**standard development process already wired in** — spec-kit (the same skills of Claude Code and Codex in every repository),
the release workflow (trunk-based: all work on `main`, `release/X.Y.0` cut from `main` at the release and kept for its patches; a pushed tag `vX.Y.Z` makes the GitHub Release),
the form of `AGENTS.md`, `CLAUDE.md` and the constitution, with a check of it in CI. Since v0.23.0 there is no linkage gate: a version holds what `main`
held when its branch was cut (BCKLG-1038), not what a PR's link says.

The stack does not matter. `AGENTS.md` of a project speaks of that project only; the organization's
process (milestones, labels, commits, models) is written once, in `galax-io/galaxio-sdlc-backlog`, and
is not copied into repositories.

## Usage

Install Copier once (isolated, not into a project venv):

```bash
uv tool install copier        # or:  pipx install copier
```

Scaffold a new project:

```bash
copier copy --trust gh:galax-io/spec-kit-galaxio-bootstrap ~/code/my-new-project
```

- `--trust` is required because the template runs post-gen tasks (optional `git init`). Without it Copier refuses to run tasks.
- Answer the prompts (or pass `--defaults --data key=value …` for non-interactive).
- Picking `stack` (scala-sbt / jvm-gradle / node / python / go / generic) pre-fills
  `image`, `install_cmd`, `build_test_cmd`, `dep_manifest`, `publish_mechanism`, the `.gitignore`
  build block, and emits a minimal build-file stub. Every default is overridable.
- `image`, `install_cmd` and `build_test_cmd` fill `.ai-sdlc/verification.yaml` ([the file of the commands](#the-file-of-the-commands)).
  The former question `commands` is not asked any more and fills nothing; an answer an earlier project gave stays valid.

Pull later template/process changes into an already-scaffolded project:

```bash
cd ~/code/my-new-project
copier update --trust
```

Copier 3-way-merges the new template version against your local edits using the
`.copier-answers.yml` it dropped at scaffold time (keep that file committed). Your
`AGENTS.md`, `CLAUDE.md`, `.ai-sdlc/verification.yaml` and constitution are never replaced.

### Copier gotchas

- **`--trust` is mandatory** for this template (it has `_tasks`). Dry-run without
  side effects: add `--pretend`.
- **The task is skippable** — `do_git` defaults to `false`, so a plain `copier copy`
  writes files only.
- **The task re-runs on `copier update`.** If you scaffolded with `do_git: true`, that
  choice is saved in `.copier-answers.yml` and the `git init && git add && commit`
  task fires again on every update (an extra auto-commit). Leave it `false` and run
  `git init` yourself if you want full control. The `do_git` task also needs a
  configured git identity (`user.name` / `user.email`) or the commit step fails.
- **No Spec Kit install runs in your project** (the `run_speckit` question is gone): the kit
  is part of the template. The constitution is yours: copy and update never replace
  `.specify/memory/constitution.md`.
- **A global git `post-checkout` hook that exits non-zero breaks Copier**, because
  Copier clones the template and checks out a tag internally. If `copier copy gh:…`
  dies on `git checkout`, that's the cause — fix the hook or run with a clean
  `GIT_CONFIG_GLOBAL`.

## Adopting a repository that already exists

`copier copy` into a repository with its own `AGENTS.md` and scripts would want to replace them,
and a later `copier update` would take every difference for a local edit. For a repository that
was not made from this template use `scripts/adopt.sh` instead:

```bash
scripts/adopt.sh --dry-run --org-repo galax-io/<repo> ~/code/<repo>   # what it would do
scripts/adopt.sh --org-repo galax-io/<repo> --tagline "…" ~/code/<repo>
```

It never replaces a file the repository has. An existing `AGENTS.md` is kept as it is; a missing one is
rendered with copier, unless `CLAUDE.md` holds the repository's own rules: those are moved to `AGENTS.md`
by hand. A missing `.ai-sdlc/verification.yaml` is added as the template renders it, to be filled in by hand; one that
exists is not replaced with any option. The missing post-checkout and commit-msg hooks, the commit subject check, the check of the rules files (`scripts/check-rules.sh`, its test and
`.github/workflows/rules.yml`) and the `deep-researcher` agent are added; a file that exists is kept and reported
as "same as" or "differs from" the template so the difference can be reviewed. It creates no
`.copier-answers.yml` and does not touch `.claude/settings.json`. Running it twice changes nothing.

`--refresh` also brings up to date what an earlier run put there: a hook file, a file of the rules check or one of
the `deep-researcher` agent that equals the template of some released tag is replaced by the current one; one that equals
no release is a local variant and is kept, with a note. It needs a checkout of this repository with its tags.

A repository adopted before v0.23.0 keeps the linkage gate's files (`scripts/check-linkage.sh`, `.claude/hooks/linkage-guard.sh`, `.githooks/pre-push`, `.github/workflows/linkage.yml` and their tests) until it removes them; `copier update` to v0.23.0 removes them, together with the hook's line in `.claude/settings.json`, and the secret `BACKLOG_READ_TOKEN` is then deleted from the repository.

## The security settings of a repository

A file of the template cannot carry them, and GitHub's free plan has no rulesets of an organization, so a new
repository gets them by a command, once:

```bash
scripts/protect.sh --dry-run galax-io/<repo>   # what it would do
scripts/protect.sh galax-io/<repo>             # needs admin rights
```

It adds two rulesets, `main` (no deletion, no force push, changes through a pull request) and `release tags`
(a tag `v*` is neither deleted nor moved), and turns on the Dependabot alerts and security updates. A ruleset that
exists is kept; one that names no branch is an error, because it protects nothing. Delete the pull request rule
where a release workflow pushes to `main`. Secret scanning and CodeQL come from the organization's security
configuration, which every new public repository gets by itself.

## The file of the commands

`.ai-sdlc/verification.yaml` is the one place that says what a repository is worked on in and how it is installed, built
and tested. It is the repository's own: neither `copier update` nor `adopt.sh` replaces one that exists.

```yaml
image: golang:1.27-bookworm # required: a public image, with a tag or a digest
install: go mod download # optional: prepares a fresh copy of the repository, once
verification: # optional: a repository of documents has none
  build: go build -trimpath -o /dev/null ./cmd/app
  test: go test ./...
```

- A command starts in the root of the repository, with `/bin/sh`, as a user who is not root: `apt-get install` does not
  work. A program goes into `$HOME/.local/bin`, and what is installed does not depend on the path of the home directory
  or of the repository.
- `verification` holds `build`, `test` or both, on lines of its own, indented: the check does not read `verification: { … }`.
- No linter or formatter is in it: those are the jobs of `lefthook.yml`.
- `install` has to succeed on the repository as it is. A new project gets no lock file, wrapper or package directory from
  the template: before the first run of the engine add `package-lock.json` (`node`), the Gradle wrapper (`jvm-gradle`) or
  the package directory (`python`).

What the template puts there, by `stack`:

| `stack` | `image` | `install_cmd` | `build_test_cmd` |
|---|---|---|---|
| `scala-sbt` | `maven:3-eclipse-temurin-25-noble` | the launcher of sbt in `$HOME/.local/bin`, then `sbt update` | `sbt compile test` |
| `jvm-gradle` | `maven:3-eclipse-temurin-25-noble` | `./gradlew dependencies` | `./gradlew build` |
| `node` | `node:26-bookworm` | `npm ci` | `npm test` |
| `python` | `ghcr.io/astral-sh/uv:0.14-python3.14-trixie` | `uv venv --relocatable && uv sync` | `uv run pytest` |
| `go` | `golang:1.27-bookworm` | `go mod download` | `go build ./... && go test ./...` |
| `generic` | `buildpack-deps:bookworm-scm` | none: the file has no `install` | a TODO to fill in |

## The form of the rules files

Every harness reads the rules by itself, in every call: Codex and agy read `AGENTS.md`, Claude Code reads
`CLAUDE.md`, whose one line `@AGENTS.md` brings it in. `scripts/check-rules.sh` holds the form, and the `rules`
workflow runs it on every pull request:

- `AGENTS.md` has Role, Stack, Structure, Test Model and Boundaries (Architecture, Release and others when
  there is something to say), and at most 24 000 bytes: agy cuts a longer file and loses its end;
- `AGENTS.md` has no Commands section: the commands are in `.ai-sdlc/verification.yaml`. Its Test Model says when a
  change is done and names the file, with no command. The check looks for the section only; a command left in another
  section is found by reading;
- `.ai-sdlc/verification.yaml` exists and names an `image`; a `verification` block, when there is one, has a `build` or
  a `test` command;
- that block has no `lint` and no `format`: formatters and linters are the jobs of `lefthook.yml`; the pre-commit hook
  runs them on what a commit stages, and the `format` workflow runs the same jobs on every file;
- no section of the organization's process is in `AGENTS.md`: Milestones, Feature milestones, Labels, Task number,
  Commits & PRs, Agents & Models, Release Process;
- the constitution has Core Principles and Governance, as in Spec Kit's template.

These files are the repository's own: neither `copier update` nor `adopt.sh` changes one that exists. So **an existing
repository moves to this form by hand, once**, in the pull request that brings the check: `bash scripts/check-rules.sh`
names the sections to delete and what is missing.

### Moving an existing repository

The first release after v0.30.0, at least a minor one, moves the commands out of `AGENTS.md`. `copier update` brings the
new `check-rules.sh` and adds `.ai-sdlc/verification.yaml` where there was none. It does not touch `AGENTS.md`, so the
check fails until the commands are moved by hand:

1. Fill `.ai-sdlc/verification.yaml` with the commands that installed, built and tested the repository. In Python they
   run through `uv`: the former answer `pytest` becomes `uv run pytest`. In Node `npm ci` moves from the tests to
   `install`: a second one would delete what the first installed.
2. Make sure that CI runs what each `# release-check` line ran, and add to CI what it does not run.
3. Move the commands a person runs by hand (integration tests, coverage, the hooks) to the README or the documentation,
   without repeating those of the file.
4. Delete the Commands section, and the commands of every other section of `AGENTS.md`, the column of commands in Test
   Model included.

`bash scripts/check-rules.sh` then exits with 0.

## What you get in a scaffolded project

```
AGENTS.md              # the rules of this repository (Role / Stack / Structure / Test Model / …)
CLAUDE.md              # -> @AGENTS.md
.ai-sdlc/verification.yaml  # the image and the commands that install, build and test it
.claude/
  settings.json        # model alias pins (env)
  agents/deep-researcher.md  # claude-opus-5-6 at high, read-only research + Codex second opinion
scripts/
  check-speckit.sh     # fails when the Spec Kit kit differs from the template's
  check-rules.sh       # fails when AGENTS.md, CLAUDE.md, verification.yaml or the constitution loses its form
  install-hooks.sh     # turns the hooks on, once per clone; needs lefthook and shfmt, in Python ruff too
  *_test.sh            # the tests of the checks and of the release and secrets workflows
cliff.toml             # the groups and layout of the release notes (git-cliff)
lefthook.yml           # the formatters and linters of the stack: the jobs of the pre-commit hook
.githooks/             # pre-commit (lefthook), commit-msg (lefthook: Conventional Commits), post-checkout (the rules files of a new worktree)
.claude/skills/speckit-*    # the Spec Kit kit: skills of Claude Code ...
.agents/skills/speckit-*    # ... and of Codex, 38 each, identical in every project
.specify/              # the kit's scripts, templates, extensions, hooks; speckit-kit.sha256 lists every file
.specify/memory/       # the project's own constitution (starting point only; never replaced)
.github/workflows/speckit.yml   # runs check-speckit.sh on every pull request
.github/workflows/rules.yml     # runs check-rules.sh on every pull request
.github/workflows/format.yml    # runs the jobs of lefthook.yml on every file
.github/workflows/release.yml   # a pushed tag vX.Y.Z makes the GitHub Release
.github/workflows/secrets.yml   # gitleaks on the commits of a pull request, or by hand on the whole history
specs/
.gitignore
```

## The release and the secret scan

`release.yml` starts on a pushed tag `vX.Y.Z`. It refuses a tag that is not on `main` or `release/X.Y.0`, then makes
the GitHub Release with git-cliff's notes. It publishes nothing to a package registry, and it makes no tag. To finish a
publication that failed, start it by hand with the existing tag.

`secrets.yml` runs gitleaks on the commits a pull request adds. Started by hand, it scans the whole history of every
ref. A finding that is no secret goes in `.gitleaksignore` by its fingerprint.

`copier update` brings both workflows to a project scaffolded before v0.27.0 and removes `release-build.yml` and
`release-phase.sh`. `AGENTS.md` is not replaced, so rewrite its release section by hand.

## Model tiers

Work is routed by the reasoning it needs, always on the newest model of each
class: deep work (complex code, reviews, research, specs, plans) runs on
`claude-opus-5-6` at high effort / Codex `gpt-6.2-sol` at xhigh / Google
`gemini-4-neon` at xhigh; light work (task generation, mechanical infra) on
`claude-sonnet-5-6` at xhigh / Codex `gpt-6.2-sol` at medium / Google
`gemini-helium` at xhigh; trivial work (simple edits, context, bookkeeping) on
`claude-haiku-5-5` at high / Codex `gpt-6.2-sol` at low / Google
`gemini-helium` at medium.

Exceptional models are opt-in because of token cost: `claude-fable-5-2` at
medium effort on Claude, `gpt-6.3-astra` at high on Codex, or
`gemini-4-carbon` at high on Google (`gemini` / `agy`). The maintainer
names the model (a node's `with.tier`, a `defaultModel` or `--model`),
nothing selects it on its own, and a vendor
fallback cannot choose the other exceptional model. The engine pins Fable
to medium. For interactive Claude Code, set it explicitly with
`claude --model claude-fable-5-2 --effort medium`; changing only `/model`
does not establish that effort. Raising effort needs an explicit instruction.

`.claude/settings.json` pins Claude Code's
`fable` / `opus` / `sonnet` / `haiku` aliases to those models, and each sub-agent in
`.claude/agents/` carries its tier's model and effort. No Spec Kit skill names a model: a skill
runs on the model of the session that calls it, or on the one the engine's node names
(galax-io/galaxio-sdlc-backlog#1049). By hand, pick the session's model by the work.

## The Spec Kit kit

Every repository holds the same Spec Kit, byte for byte: the skills of Claude Code
(`.claude/skills/speckit-*`) and Codex (`.agents/skills/speckit-*`), 38 each, and the files
they run on under `.specify/`. It is **generated once, here**, by the pinned Spec Kit CLI
(`KIT_VERSION` in `scripts/build-speckit-kit.sh`), committed to `template/`, and listed with
its hashes in `.specify/speckit-kit.sha256`. Nothing runs `specify` in a project.

```bash
scripts/build-speckit-kit.sh           # regenerate template/ (needs `specify` at exactly KIT_VERSION, network, git)
scripts/build-speckit-kit.sh --check   # fail when template/ is stale; CI runs this
```

A **layer** is the exception for one repository: the skills of the commands a preset under
`presets/<name>/` wraps, built by `scripts/build-speckit-layer.sh <name>` (and `--check`, which CI runs)
under `layers/<name>/` and put in a repository by `scripts/adopt.sh --speckit --overlay <name> <dir>`.
There is no preset today: every repository runs Spec Kit's own commands.

Changing Spec Kit (a new version, an extension, a preset) is a pull request to this
repository: bump `KIT_VERSION` or edit `setup-speckit.sh`, regenerate, tag, and the
projects take it with `copier update --trust` (or `scripts/adopt.sh --speckit <dir>`
for a repository not made from the template). In a project, `scripts/check-speckit.sh`
and the `speckit` workflow fail on any difference (`MODIFIED`, `MISSING`, `EXTRA`).

**First move of an existing repository onto the kit takes two steps**, because its
`.specify/` and skills were written by some other Spec Kit version and `copier update` would
meet 60-odd conflicts:

```bash
scripts/adopt.sh --speckit ~/code/repo     # the kit replaces what is there (--dry-run shows it); commit
cd ~/code/repo && copier update --trust    # only the process files change now; setup-speckit.sh is deleted
```

(`adopt.sh --speckit` alone is enough for a repository without `.copier-answers.yml`.) Later
releases need `copier update --trust` only.

Left out of the kit, because they differ on every run or belong to one checkout: the CLI's
registries and integration manifests, the extension cache and backups, `feature.json` — git
ignores them in projects. `.specify/memory/` (the constitution) is the project's own.

## spec-kit components installed

| kind      | id                    | source                                            | notes |
|-----------|-----------------------|---------------------------------------------------|-------|
| extension | `agent-context`       | catalog (native)                                  | manages CLAUDE.md/AGENTS.md context |
| extension | `bug`                 | catalog (native)                                  | bug triage workflow |
| extension | `git`                 | catalog (native)                                  | feature-branch workflow |
| extension | `worktrees`           | `dango85/spec-kit-worktree-parallel` v1.3.2       | parallel git worktrees |
| extension | `harness`             | `formin/spec-kit-harness` v1.0.0                  | research/verification harness |
| extension | `spectest`            | `jigarkhwar/spec-kit-spectest` v1.1.0    | test generation (fork — see below) |
| extension | `changelog`           | `jigarkhwar/spec-kit-changelog` v1.2.0   | changelog/release notes (fork — see below) |
| extension | `tdd`                 | `d0whc3r/spec-kit-tdd` v2.0.1             | test-driven implementation loop (`before_implement` hook disabled for Workflow orchestration) |

**Maintained in our forks:** the original `Quratulain-bilal` `spectest`/`changelog`
extensions were broken — their `v1.0.0` manifests fail `specify`'s validator
(spectest: commands not namespaced under the extension id; changelog: wrong
`requires` key, hook missing `command`, bare-string commands) and their commands
read the spec from `.specify/spec.md` instead of `specs/<feature>/spec.md`. We
maintain fixed copies in our own forks — these are the canonical source for this
template, not a temporary patch (pin each fork to a working tag, bump on re-tag):
[jigarkhwar/spec-kit-spectest](https://github.com/jigarkhwar/spec-kit-spectest),
[jigarkhwar/spec-kit-changelog](https://github.com/jigarkhwar/spec-kit-changelog).

## Work on the template

The commands that install and test this repository are in `.ai-sdlc/verification.yaml`. Besides them:

```bash
brew install lefthook shfmt && scripts/install-hooks.sh   # once per clone: the hook runs lefthook.yml, CI runs the same
copier copy --trust --pretend --defaults --vcs-ref=HEAD --data project_name=X --data org_repo=o/r . /tmp/out   # a trial render
scripts/build-speckit-kit.sh [--check]                    # regenerate the kit in template/ (network); --check fails when it is stale
```

## Notes / gotchas (learned the hard way)

- **No `--force` for normal installs.** `--force` reinstalls an extension *over* an
  existing (possibly customized) copy and overwrites its files. The installer is
  additive by default — it skips what's already installed.
- **The kit holds no preset.** Once `.specify/presets/<id>/preset.yml` exists, Spec Kit's template
  resolver needs Python with PyYAML, and `specify`, `plan` and `tasks` stop without it, even for a
  preset that only replaces commands. `scripts/kit-templates_test.sh` keeps the kit free of one.
- **Community installs are interactive.** `specify ... --from <url>` prompts
  `Untrusted Source — Continue? [y/N]`; non-interactively it aborts. `setup-speckit.sh`
  auto-answers `y`. Running an agent that does this may be blocked by a safety
  classifier when the external URL/repo originates from tool output rather than your
  own message — run the script yourself, or grant a Bash permission rule.
- **Claude Code and Codex both get every skill.** Spec Kit writes extension
  skills into the default integration only, so `setup-speckit.sh` makes Codex the
  default, then Claude Code. It runs only inside
  `scripts/build-speckit-kit.sh` (and the legacy `bootstrap.sh --speckit`).
- **One failed install must not abort the rest** — the installer collects failures
  and reports them at the end (don't reintroduce `set -e` aborts in the install loop).
