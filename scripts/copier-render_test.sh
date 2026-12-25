#!/usr/bin/env bash
#
# copier-render_test.sh — tests for what a repository receives from the template: .ai-sdlc/verification.yaml
# of its stack, and an update from a released version that leaves the repository's own file alone.
#
# The real copier renders a clone of this checkout, uncommitted work included. It runs from the cache of uv
# (`uvx copier@9.19.2 --version` fills it once), so the suite needs no network; without copier it fails,
# it does not skip. The released version is a commit of the history: a shallow checkout fails too.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@test.example GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@test.example

COPIER=copier@9.19.2
RELEASED=v0.28.0
RELEASED_COMMIT=1ece312666bacd213b5dbb427ba8a51971b41a8a
FILE=.ai-sdlc/verification.yaml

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
check() { if [ "$2" -eq 0 ]; then ok "$1"; else bad "$1" "$3"; fi; }
is() { # description, wanted, got
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "wanted '$2', got '$3'"; fi
}
finish() {
  printf '\n%d passed, %d failed\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
  exit
}

copier() { uvx --offline "$COPIER" "$@"; }
value() { # key... — the value in $FILE of $project, read as YAML; "<none>" when the key is not there
  [ -f "$project/$FILE" ] || {
    echo "<no file>"
    return
  }
  uvx --offline --from "${COPIER/@/==}" python -I -c '
import sys, yaml
value = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
for key in sys.argv[2:]:
    value = value.get(key) if isinstance(value, dict) else None
print("<none>" if value is None else value)
' "$project/$FILE" "$@" 2>&1 | tail -1
}

echo "copier-render"
if copier --version >"$tmp/out" 2>&1; then ok "copier runs from the cache of uv"; else
  bad "copier runs from the cache of uv" "$(cat "$tmp/out"); fill it with: uvx $COPIER --version"
  finish
fi

# The template as a repository of its own: the released version, and this checkout as the next one.
source="$tmp/template"
{
  git clone -q "$root" "$source" &&
    git -C "$source" tag -f "$RELEASED" "$RELEASED_COMMIT" &&
    git -C "$source" ls-files -z | (cd "$source" && xargs -0 rm -f) &&
    (cd "$root" && git ls-files -co --exclude-standard -z | while IFS= read -r -d '' f; do
      [ ! -e "$f" ] || printf '%s\0' "$f"
    done | tar -cf - --null -T -) | tar -xf - -C "$source" &&
    git -C "$source" add -A && git -C "$source" commit -q --allow-empty -m next && git -C "$source" tag v99.0.0
} >"$tmp/out" 2>&1
check "the history holds $RELEASED" $? "$(cat "$tmp/out")"

render() { # name, version, copier's --data... — the project $tmp/<name>, made from the template
  local name="$1" version="$2" data=() answer
  shift 2
  for answer in "$@"; do data+=(--data "$answer"); done
  copier copy --trust --defaults --vcs-ref "$version" --data project_name=demo --data org_repo=galax-io/demo \
    "${data[@]}" "$source" "$tmp/$name" >"$tmp/$name.out" 2>&1
}
update() { # brings $project to the newest version of the template
  git -C "$project" init -q && git -C "$project" add -A && git -C "$project" commit -q -m project &&
    copier update --trust --defaults "$project"
} >"$tmp/out" 2>&1

# What does not depend on another project is rendered side by side.
command="sh -c \"make 'all: fast'\" && echo 'a: \"b\"' # {x}, \\n"
for stack in scala-sbt jvm-gradle node python go generic; do
  render "new-$stack" v99.0.0 "stack=$stack" &
done
render quoted v99.0.0 stack=go "build_test_cmd=$command" "install_cmd=$command" &
render released "$RELEASED" stack=go "commands=# test  make check" "build_test_cmd=make check" &
render own v99.0.0 stack=go &
wait

maven=maven:3-eclipse-temurin-25-noble
while IFS='|' read -r stack image install test; do
  project="$tmp/new-$stack"
  [ -f "$project/$FILE" ]
  check "$stack: the project is rendered with its file of commands" $? "no $FILE; $(tail -3 "$project.out")"
  is "$stack: the image" "$image" "$(value image)"
  case "$stack" in
    scala-sbt)
      got="$(value install)"
      # shellcheck disable=SC2016 # the home directory is that of whoever runs the command
      grep -qE '\$HOME/\.local/bin.* && .*sbt" update$' <<<"$got"
      check "$stack: the install command puts sbt in the home directory, then runs its update" $? "$got"
      ;;
    *) is "$stack: the install command" "$install" "$(value install)" ;;
  esac
  is "$stack: the test command" "$test" "$(value verification test)"
  found="$(grep -nE '\{\{|\}\}|\{%|(^|[^a-z])pip([^a-z]|$)' "$project/$FILE" 2>&1)"
  [ -z "$found" ]
  check "$stack: nothing of the template and no pip is left in the file" $? "$found"
  (cd "$project" && bash scripts/check-rules.sh) >"$tmp/out" 2>&1
  check "$stack: the project passes the check it receives" $? "$(cat "$tmp/out")"
done <<STACKS
scala-sbt|$maven||sbt compile test
jvm-gradle|$maven|./gradlew dependencies|./gradlew build
node|node:26-bookworm|npm ci|npm test
python|ghcr.io/astral-sh/uv:0.14-python3.14-trixie|uv venv --relocatable && uv sync|uv run pytest
go|golang:1.27-bookworm|go mod download|go build ./... && go test ./...
generic|buildpack-deps:bookworm-scm|<none>|TODO build+test cmd
STACKS

project="$tmp/new-generic"
[ -f "$project/$FILE" ] && ! grep -q '^install' "$project/$FILE"
check "generic: the file has no install key" $? "$(cat "$project/$FILE" 2>&1)"

project="$tmp/quoted"
is "an answer with quotes and colons is the same string in the file: test" "$command" "$(value verification test)"
is "an answer with quotes and colons is the same string in the file: install" "$command" "$(value install)"

project="$tmp/released"
cp "$project/AGENTS.md" "$tmp/agents"
update
check "copier update from $RELEASED takes the answers given there, the list of commands among them" $? "$(tail -5 "$tmp/out")"
is "copier update from $RELEASED adds the file with the command answered there" "make check" "$(value verification test)"
cmp -s "$project/AGENTS.md" "$tmp/agents"
check "copier update from $RELEASED leaves AGENTS.md alone" $? "$(diff "$tmp/agents" "$project/AGENTS.md" | head -5)"

own=$'image: registry.example/own:1\nverification:\n  test: make own'
project="$tmp/own"
mkdir -p "$project/.ai-sdlc"
printf '%s\n' "$own" >"$project/$FILE"
for f in "$source"/template/.ai-sdlc/*; do [ ! -f "$f" ] || printf '# a later version\n' >>"$f"; done
git -C "$source" commit -q --allow-empty -am later && git -C "$source" tag v99.1.0
update && grep -q 'v99.1.0' "$project/.copier-answers.yml"
check "copier update brings a later version of the template" $? "$(tail -5 "$tmp/out")"
is "copier update leaves the file a repository wrote alone" "$own" "$(cat "$project/$FILE")"

finish
