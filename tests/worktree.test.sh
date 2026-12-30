#!/bin/bash
# Tests for skills/worktree: create/push/pr/cleanup work from any cwd in the repo by moving to
# the main worktree. Uses throwaway repos with a local bare origin; no network, no gh.
#
#   bash tests/worktree.test.sh

set -u
export GIT_TERMINAL_PROMPT=0

WT="$(cd "$(dirname "$0")/.." && pwd)/skills/worktree/scripts/worktree.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/wt-test.XXXXXX")" || exit 1
TMP="$(cd "$TMP" && pwd -P)" || exit 1
trap 'rm -rf "$TMP"' EXIT
REPO="$TMP/my repo"
FEAT="$REPO/.worktree/feat"
PASS=0; FAIL=0

setup() {
  rm -rf "$REPO" "$TMP/origin.git"
  git init -q --bare "$TMP/origin.git"
  mkdir -p "$REPO/sub"
  ( cd "$REPO" || exit 1
    git init -q
    git config user.email t@example.com; git config user.name tester
    echo '.worktree/' > .gitignore; echo x > sub/file
    git add .; git commit -q -m init; git branch -M main
    git remote add origin "$TMP/origin.git"; git push -q origin main
    git worktree add -q -b feat .worktree/feat
    git worktree add -q -b other .worktree/other ) >/dev/null 2>&1
}

run() { local dir="$1"; shift; OUT="$( cd "$dir" && WORKTREE_SKIP_TESTS=1 "$BASH" "$WT" "$@" 2>&1 )"; RC=$?; }
check() {
  if eval "$2"; then PASS=$((PASS+1))
  else FAIL=$((FAIL+1)); printf 'FAIL: %s\n  RC=%s OUT=<<%s>>\n' "$1" "$RC" "$OUT"; fi
}
says() { printf '%s' "$OUT" | grep -qF -- "$1"; }
commit_feat() { echo y > "$FEAT/new"; git -C "$FEAT" add new; git -C "$FEAT" commit -q -m new; }
pushed() { [ "$(git -C "$REPO" rev-parse feat)" = "$(git -C "$TMP/origin.git" rev-parse feat 2>/dev/null)" ]; }

# ---------------------------------------------------------------- cleanup ----
setup; run "$FEAT" cleanup feat
check 'cleanup from inside its own worktree: removed, branch kept' \
  '[ $RC -eq 0 ] && [ ! -d "$FEAT" ] && git -C "$REPO" show-ref -q --verify refs/heads/feat'
check 'cleanup tells the caller its cwd is gone and where to go' 'says "cd '"'"'$REPO'"'"'"'
setup; run "$FEAT/sub" cleanup feat --tail 20
check 'cleanup from a worktree subdirectory, with an output flag' '[ $RC -eq 0 ] && [ ! -d "$FEAT" ]'
setup; run "$FEAT" cleanup other
check 'cleanup from another worktree: only the named one goes, no cwd notice' \
  '[ $RC -eq 0 ] && [ -d "$FEAT" ] && [ ! -d "$REPO/.worktree/other" ] && ! says "no longer exists"'
setup; run "$REPO/sub" cleanup feat
check 'cleanup from a main-worktree subdirectory' '[ $RC -eq 0 ] && [ ! -d "$FEAT" ]'
setup; echo wip > "$FEAT/untracked"; run "$FEAT" cleanup feat
check 'cleanup still refuses to drop uncommitted work' '[ $RC -ne 0 ] && [ -f "$FEAT/untracked" ]'

# ------------------------------------------------------ push / pr / create ----
setup; commit_feat; run "$FEAT" push feat
check 'push from inside the worktree' '[ $RC -eq 0 ] && pushed'
setup; commit_feat; run "$FEAT" pr feat
check 'pr from inside the worktree' '[ $RC -eq 0 ] && pushed'
setup; run "$FEAT" create next
check 'create from inside a worktree lands under the main root' \
  '[ $RC -eq 0 ] && [ -d "$REPO/.worktree/next" ] && [ ! -d "$FEAT/.worktree" ]'

# ------------------------------------------------------------------ guard ----
setup; git -C "$REPO" checkout -q -b stray; run "$FEAT" cleanup feat
check 'main worktree off its base branch is still refused' \
  '[ $RC -ne 0 ] && [ -d "$FEAT" ] && says "on the base branch"'

# -------------------------------------------------------------- submodule ----
setup; git init -q "$TMP/super"
git -C "$TMP/super" -c protocol.file.allow=always submodule add -q "$REPO" mod >/dev/null 2>&1
SUB="$TMP/super/mod"; git -C "$SUB" worktree add -q -b subfeat .worktree/subfeat >/dev/null 2>&1
run "$SUB/.worktree/subfeat" cleanup subfeat
check 'inside a submodule worktree: refused, nothing removed' '[ $RC -ne 0 ] && [ -d "$SUB/.worktree/subfeat" ]'
run "$SUB" cleanup subfeat
check 'from the submodule root: removed' '[ $RC -eq 0 ] && [ ! -d "$SUB/.worktree/subfeat" ]'

echo "pass: $PASS  fail: $FAIL"
[ "$FAIL" -eq 0 ]
