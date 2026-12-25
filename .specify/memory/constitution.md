# spec-kit-galaxio-bootstrap Constitution

## Scope

This repository is the Copier template every repository of galax-io is stamped from, and the single place where the
shared Spec Kit kit is generated. It owns the form of the rules files, the kit, the shipped checks and workflows, and
the two ways they reach a repository, `copier update` and `scripts/adopt.sh`. A defect here reaches every repository
on its next update, so the principles protect the repositories downstream first.

## Core Principles

### I. The Kit Is Generated, Never Hand-Edited

- The kit in `template/` (`template/.claude/skills`, `template/.agents/skills`, `template/.specify/` including
  `template/.specify/speckit-kit.sha256`) MUST be produced only by `scripts/build-speckit-kit.sh`.
- A change to the kit MUST NOT be made by editing those files; it is made by changing `KIT_VERSION` in
  `scripts/build-speckit-kit.sh` or `setup-speckit.sh`, then regenerating, in the same pull request.
- A layer (`layers/<name>/`: the skill files a preset changes, and their hashes in
  `.specify/speckit-overlay.sha256`) MUST be produced only by `scripts/build-speckit-layer.sh` from
  `presets/<name>/` and the kit, never edited by hand. A layer MUST NOT change `template/`, and the build MUST fail
  unless the kit's own command is whole inside the layer's.

Rationale: every repository must hold the same skills byte for byte; only a reproducible generator that CI re-runs
can prove that `template/` holds nothing nobody generated.

### II. One Pinned Spec Kit for the Organization

- `KIT_VERSION` in `scripts/build-speckit-kit.sh` MUST be the only place the Spec Kit version is chosen; the build
  MUST refuse a `specify` CLI of any other version.
- Nothing shipped to a project MAY run `specify` there: no template task, no shipped script. Projects receive the
  kit only by `copier update` or `scripts/adopt.sh --speckit`.
- No skill of the kit or of a layer MUST name a model in its frontmatter: the session that calls it, or the
  engine's node, chooses the model (galax-io/galaxio-sdlc-backlog#1049).

Rationale: a CLI run inside a project produces a kit that differs from every other repository's; the pin keeps the
organization on one reviewed version.

### III. The Project's Own Files Are Never Replaced

- A project's `AGENTS.md`, `CLAUDE.md`, `.ai-sdlc/verification.yaml` and `.specify/memory/` (its constitution and
  `.constitution-template.json`)
  MUST stay in `_skip_if_exists` of `copier.yml` and MUST NOT be replaced by `scripts/adopt.sh`, with any option; the
  starting point is added only when missing. `.specify/memory/` MUST NOT be listed in the manifest.
- `.specify/feature.json`, skills that are not `speckit-*`, and the Specify CLI state are outside the kit and MUST NOT
  be counted as the kit by `template/scripts/check-speckit.sh`.

Rationale: the constitution and `AGENTS.md` are each repository's own law; a template that overwrote them would erase
the very rules its changes are checked against.

### IV. `copier update` Applies Cleanly From the Previous Tag

- A template change MUST be applicable by `copier update --trust` to a repository generated at the previous released
  tag without destroying the repository's local edits.
- A change that cannot be applied that way MUST ship a documented path, and the release notes MUST say so.
- Every rendered template MUST render on every `stack` choice in `copier.yml` with no stray `{{ }}`.

Rationale: `copier update` is how changes reach every repository of the organization; an update that conflicts or
clobbers edits stops the rollout or silently loses a project's own text.

### V. adopt.sh Adds, It Does Not Replace

- Without `--speckit`, `scripts/adopt.sh` MUST NOT replace or remove a file the target repository has: missing files
  are added, an existing one is kept and reported as same or different.
- `--refresh` MAY replace a file only when it equals the template of some released tag; a local variant MUST be kept.
- `--speckit` MAY replace only the kit (the `speckit-*` skills and `.specify/` outside `.specify/memory/` and
  `feature.json`) and the files that come with it. With `--overlay <name>` it also puts the files of that one
  layer over the kit's and adds the overlay manifest; without `--overlay` it removes the manifest.
- `scripts/adopt.sh` MUST NOT create `.copier-answers.yml` or edit `.claude/settings.json`, and a second run MUST
  change nothing.

Rationale: many repositories of the organization were not made from the template; adoption must be safe to run on them
unattended and leave every difference reviewable.

### VI. Shipped Workflows Pin Actions by Digest

- Every third-party action used in `template/.github/workflows/` and `.github/workflows/` MUST be referenced by
  full commit SHA with a version comment (`@<sha> # vX.Y.Z`), never by a moving tag.
- Every workflow there MUST declare an explicit `permissions:` block, read-only unless a job needs more.

Rationale: these workflows run in every repository; v0.8.2 was cut because a repository's pin check refused an
unpinned `@v7`.

### VII. Released Tags Are Immutable Semver

- Releases MUST be `vX.Y.Z` tags following semantic versioning; a pushed tag MUST NOT be moved, deleted or reused.
- A fix to a release is a new patch tag; a change that needs a migration step (Principle IV) is at least a minor.
- Each release MUST have a GitHub Release whose notes state what changed and any upgrade step.

Rationale: `.copier-answers.yml` of every project records the tag it was built from, and `adopt.sh --refresh`
recognises earlier output by released tags; moving a tag breaks both.

### VIII. Test-Driven Development and Documentation-Only Comments (NON-NEGOTIABLE)

Every behavior change is driven by a test that failed first, and code comments serve documentation only.

- A test exists and has been observed failing, for the right reason, before the code that makes it pass.
  The failure output is recorded in `specs/<feature>/tdd/cycle-log.md`.
- Test tasks are not optional. `tasks.md` places each behavior's test task before its implementation task,
  and the implementation task is not started until the test is red.
- Tests are never weakened, skipped, deleted, or filtered out to reach green. When a test and the code
  disagree, `spec.md` decides which is wrong.
- Every acceptance criterion in `spec.md` has at least one acceptance test that exercises the real entry
  point.
- Refactoring happens only on a green suite, and never changes a test in the same commit as a behavior
  change.
- Test strength is verified, not assumed: mutation testing on the changed files where a mutation tool
  exists, and a deliberate-mutant spot check where it does not.
- **Documentation-only comments:** Code comments MUST be used strictly for documentation attached to
  packages or declarations (public API docs, docstrings, generated or contract documentation) and mandatory
  tool directives (`// Deprecated:`, `//nolint:` with reason, `//go:`, `# shellcheck disable=`, action SHA
  version pins, or compiler-warning suppressions). Explanatory comments inside function, method, or test
  bodies — whether explaining what or why, or excusing hacks, workarounds, or unclear code — are FORBIDDEN:
  fix the underlying code or design so it is self-explanatory. Where code you change holds such a comment,
  remove it and rework the code it excuses.
- **A script's rule is what its hermetic suite asserts:** a documented rule with no failing-then-passing case is not
  enforced.

Rationale: changes here stamp every downstream repository; requiring failing tests before behavior and
keeping comments strictly for documentation prevents unverified scripts and silent workarounds from
propagating across the organization.

### IX. What a Repository Receives Is a Public Interface

- The public surface is what stamped repositories depend on: the `copier.yml` question names and the answers file, the
  paths of shipped files, the manifest format of `.specify/speckit-kit.sha256`, the output of `check-speckit.sh`
  (`MODIFIED`, `MISSING`, `EXTRA`) and of `check-rules.sh` (`MISSING`, `LINT`, `PROCESS`, `TOO LONG`), and the command
  line of `adopt.sh`.
- Renaming or removing any of them MUST be approved by the maintainer before it is planned and MUST come with the
  migration path Principle IV requires.

Rationale: every repository of the organization runs these files unattended; a renamed path or question breaks them on
an update nobody here sees.

### X. One Form of the Rules Files

- The `AGENTS.md` the template renders MUST speak of its repository only. The organization's process (milestones,
  releases of other repositories, labels, task numbers, commits and pull requests, models) MUST NOT be in it, nor a
  link to it: it is written once, in `galax-io/galaxio-sdlc-backlog`.
- The document templates of the kit MUST stay as Spec Kit generates them.
- The image a repository is worked on in and the commands that install, build and test it MUST be in its
  `.ai-sdlc/verification.yaml` and nowhere in `AGENTS.md`, which names the file. A repository of documents names the
  image only.
- Formatters and linters MUST be jobs of `lefthook.yml`, run by the pre-commit hook and by CI, and MUST NOT be in
  `.ai-sdlc/verification.yaml`.
- `template/scripts/check-rules.sh` MUST hold the form: the sections of `AGENTS.md` with no Commands among them, at most
  24 000 bytes, `.ai-sdlc/verification.yaml` with an image, the sections of the constitution. A change of the form is a change of the template and of that check in
  one pull request.
- This repository MUST pass the check it ships.

Rationale: a harness reads these files by itself in every call. A copy of the process in each repository drifted in
every one of them, and agy cuts a file that is too long and loses its end. A command written in two places drifts the
same way, and one that a program reads needs a form a program can check.

## Governance

- This constitution supersedes every other practice document in the repository; `AGENTS.md` MUST agree with it, and
  where the two conflict this document wins.
- It is changed by a pull request that the maintainer merges.
- Versioning: MAJOR — a principle is removed or redefined incompatibly; MINOR — a principle is added or materially
  expanded; PATCH — wording with no change of meaning.
- A plan's Constitution Check names only the principles the change touches.

**Version**: 5.0.0 | **Ratified**: 2026-10-20 | **Last Amended**: 2026-12-25
