---
detected_at: 624230c
ecosystems: [bash]
default: bash
stacks:
  bash:
    cwd: .
    runner: bash
    single: null
    file: bash {file}
    suite: rc=0; for t in .githooks/*_test.sh hooks/*_test.sh scripts/*_test.sh template/scripts/*_test.sh; do bash "$t" || rc=1; done; [ "$rc" = 0 ]
    watch: null
    coverage: null
    mutation: null
    acceptance: null
    property: null
    approval: null
    contract: null
    test_glob: "**/*_test.sh"
    exemplar:
      unit: scripts/adopt_test.sh
      acceptance: null
    helpers: []
verified: [file, suite]
suite_baseline: green
suite_seconds: 63
---

# TDD Stack Profile

## Conventions to match

- Hermetic bash test suites live in `.githooks/*_test.sh`, `hooks/*_test.sh`, `scripts/*_test.sh`, and `template/scripts/*_test.sh` (10 suites totaling 334 assertions).
- Every suite runs offline with `mktemp -d` isolation, `trap 'rm -rf "$tmp"' EXIT`, `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1`, and local stubs on `PATH` (such as stub `copier`, `specify`, `python3`, or `gh`).
- Assertions (`ok`, `bad`, `check`) and fixture builders are inline in each `*_test.sh` file; there are no shared test helper modules.
- Unit exemplars to imitate: `scripts/adopt_test.sh` for adoption/process behavior, `template/scripts/release-phase_test.sh` for release-phase git orchestration, and `scripts/tdd-kit_test.sh` / `scripts/kit-templates_test.sh` for generated Spec Kit kit invariants.

## Notes and constraints

- `single` is `null` because standalone bash `*_test.sh` scripts do not accept a test-name filter; passing a nonexistent name still runs all cases and exits `0`. The TDD loop must run whole test files (`bash {file}`).
- Full hermetic suite ran in 63 seconds (334 passed, 0 failed across all 10 `*_test.sh` files). Because 63 seconds is relatively slow for tight red-green-refactor cycles, run `bash {file}` for the targeted script during inner cycles and run the full `suite` before every commit.
- `watch`, `coverage`, `mutation`, `property`, `approval`, and `contract` are `null`: no bash coverage, mutation, property-based, snapshot, or contract test tools are configured. Deliberate-mutant spot checks substitute for mutation testing.
- `acceptance` is `null` as a single automated profile command, though two non-unit checks exist: `copier copy --trust --pretend --defaults --data project_name=Probe --data org_repo=galax-io/probe . /tmp/copier-probe-check` (verified locally) and CI's `scripts/build-speckit-kit.sh --check` / `scripts/build-speckit-layer.sh --check` (requires `specify` CLI v1.4.7 and GitHub network access; not run locally).
- Additional local lint/format checks verified green: `bash -n` on root/template shell scripts and `shfmt -i 2 -ci -d` on `*.sh` (excluding `.specify`, `.claude/skills`, `.agents/skills`, and `template`).
