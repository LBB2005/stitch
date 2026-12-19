#!/bin/bash
# Runs loop 1: fresh `claude -p` passes, one bug each, until .goal/check.sh passes or a stop rule fires.
# Usage (from the repo root, in a terminal): .goal/run-loop.sh
# Env: MAX_PASSES (25), PASS_BUDGET (5 USD), GRADE_BUDGET (2 USD)
set -uo pipefail
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)" || exit 2

TAG=goal-loop-1-setup
LOCK=goal-loop-1-lock
BRANCH=goal/bug-scan-1
MAX=${MAX_PASSES:-25}; BUDGET=${PASS_BUDGET:-5}; GRADE_BUDGET=${GRADE_BUDGET:-2}
LOG=build/goal/run.log
LOCKED=".goal/GOAL.md .goal/check.sh .goal/GRADER.md .goal/PROMPT.md .goal/run-loop.sh .goal/guard.sh .claude/settings.json Stitch/App/DocumentDemo.swift"
mkdir -p build/goal .goal/grades

say() { echo "$*" | tee -a "$LOG"; }
[ "$(git branch --show-current)" = "$BRANCH" ] || { echo "Switch to $BRANCH first."; exit 2; }
for t in "$TAG" "$LOCK"; do git rev-parse -q --verify "refs/tags/$t" >/dev/null || { echo "Tag $t is missing."; exit 2; }; done
command -v claude >/dev/null || { echo "claude is not on PATH."; exit 2; }

locks_ok() {
  local old; old=$(git ls-tree -r --name-only "$TAG" -- StitchTests)
  git diff --quiet "$LOCK" -- $LOCKED $old
}

# Grades every fixed or already-fixed bug whose latest Fix/Verify commit has no grade yet.
grade_pending() {
  local id status latest commits g out verdict
  while read -r id status _; do
    case "$status" in fixed|already-fixed) ;; *) continue ;; esac
    latest=$(git log --format='%H %s' "$TAG..HEAD" | grep -E "^[0-9a-f]+ (Fix|Verify) $id:" | head -1 | cut -d' ' -f1)
    [ -z "$latest" ] && continue
    g=.goal/grades/$id.md
    [ -f "$g" ] && head -1 "$g" | grep -q "^GRADED $latest" && continue
    commits=$(git log --reverse --format='%H %s' "$TAG..HEAD" | grep -E "^[0-9a-f]+ (Repro|Fix|Verify) $id:" | cut -d' ' -f1)
    say "  grading $id (${latest:0:7})"
    out=$(mktemp)
    {
      cat .goal/GRADER.md
      echo; echo "# The bug: $id (from docs/audits/BUG-SCAN.md; line numbers are from commit 68cfef8)"; echo
      awk -v id="$id" '$0 ~ "^### "id"\\." {on=1; print; next} on && /^### / {exit} on {print}' docs/audits/BUG-SCAN.md
      echo; echo "# Project rules: CLAUDE.md"; echo; cat CLAUDE.md
      echo; echo "# The commits, oldest first (Repro/Verify adds the test; Fix changes the app)"; echo
      for c in $commits; do git show --stat --patch "$c" -- . ':(exclude).goal/progress.md'; echo; done
      echo; echo "You may Read, Grep and Glob files in the repo to check surrounding code. Do not change anything."
    } > "$out"
    claude -p --permission-mode dontAsk --allowedTools "Read,Grep,Glob" --max-budget-usd "$GRADE_BUDGET" < "$out" > "$out.res" 2>>"$LOG"
    { echo "GRADED $latest"; echo; cat "$out.res"; } > "$g"
    rm -f "$out" "$out.res"
    verdict=$(grep -v '^[[:space:]]*$' "$g" | tail -1)
    say "  $id: $verdict"
    git add "$g" && git commit -q -m "Grade $id: ${verdict#VERDICT: }" -- "$g"
  done < <(grep -E "^[HM][0-9]+ " .goal/status.md)
}

report() {
  say ""; say "RESULT: $1"
  say "Passes: $2"
  say "$(grep -E '^[HM][0-9]+ ' .goal/status.md | awk '{print $2}' | sort | uniq -c | tr '\n' ' ')"
  [ -f build/goal/check.txt ] && cat build/goal/check.txt | tee -a "$LOG"
  say "Checks untouched since $LOCK: $(locks_ok && echo yes || echo NO)"
  say "Log: $LOG   Notes: .goal/progress.md   Grades: .goal/grades/"
}

idle=0
for i in $(seq 1 "$MAX"); do
  locks_ok || { report "STOPPED (a locked check or old test was changed; see git diff $LOCK)" "$((i-1))"; exit 1; }
  before=$(git rev-parse HEAD)
  say ""; say "=== pass $i of $MAX  $(date '+%H:%M') ==="
  claude -p --permission-mode auto --max-budget-usd "$BUDGET" < .goal/PROMPT.md 2>&1 | tail -40 >> "$LOG"
  grade_pending
  .goal/check.sh > build/goal/check.txt 2>&1; ok=$?
  sed 's/^/  /' build/goal/check.txt | grep -E "^  (PASS|FAIL|ALL|CHECKS)" | tee -a "$LOG"
  if [ $ok = 0 ]; then
    if grep -qE "^[HM][0-9]+ blocked( |$)" .goal/status.md; then report "PASSED, WITH BUGS BLOCKED (need Liam)" "$i"
    else report "PASSED" "$i"; fi
    exit 0
  fi
  if [ "$(git rev-parse HEAD)" = "$before" ]; then idle=$((idle+1)); else idle=0; fi
  [ $idle -ge 3 ] && { report "STOPPED (3 passes in a row made no commits)" "$i"; exit 1; }
done
report "CAP REACHED ($MAX passes)" "$MAX"; exit 1
