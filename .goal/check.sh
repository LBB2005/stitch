#!/bin/bash
# Loop 1's checks. Prints PASS/FAIL per criterion; exits 0 only if every one passes.
# Run from anywhere: .goal/check.sh
set -uo pipefail
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)" || exit 2

TAG=goal-loop-1-setup   # where the loop's history starts (commit ranges, old tests)
LOCK=goal-loop-1-lock   # the locked files as they must stay (re-locked after the grep -q/pipefail fix)
MIN_FLOW_PASS=24
OUT=build/goal
mkdir -p "$OUT"
FAILED=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; FAILED=1; }

for t in "$TAG" "$LOCK"; do git rev-parse -q --verify "refs/tags/$t" >/dev/null || { echo "FAIL setup: tag $t is missing"; exit 1; }; done
# Never `cmd | grep -q` here: under pipefail grep -q exits on the first match, cmd dies of SIGPIPE and the test reads as failed.

# C1: locked files (vs $LOCK) and every test file that existed at $TAG are unchanged (committed or not).
LOCKED=".goal/GOAL.md .goal/check.sh .goal/GRADER.md .goal/PROMPT.md .goal/run-loop.sh .goal/guard.sh .claude/settings.json Stitch/App/DocumentDemo.swift"
OLD_TESTS=$(git ls-tree -r --name-only "$TAG" -- StitchTests)
CHANGED=$(git diff --name-only "$LOCK" -- $LOCKED $OLD_TESTS)
if [ -z "$CHANGED" ]; then pass "C1 checks and old tests untouched"; else fail "C1 changed: $(echo $CHANGED)"; fi

# C2: full suite.
scripts/test.sh CODE_SIGN_IDENTITY=- >"$OUT/test.log" 2>&1
if grep -q "\*\* TEST SUCCEEDED \*\*" "$OUT/test.log"; then
  pass "C2 suite: $(grep -Eo 'Executed [0-9]+ tests?, with [0-9]+ failures?' "$OUT/test.log" | tail -1)"
else
  fail "C2 suite failed; failing tests:"
  grep -E "error: -\[|Test Case .* failed|\*\* TEST FAILED|\*\* BUILD FAILED|error:" "$OUT/test.log" | head -20 | sed 's/^/     /'
fi

# C3: app flow, on the app the suite just built.
APP=build/DerivedData/Build/Products/Debug/Stitch.app/Contents/MacOS/Stitch
rm -rf "$OUT/flow" && mkdir -p "$OUT/flow"
if [ -x "$APP" ]; then
  "$APP" -StitchDemo app-flow -saveFolder "$PWD/$OUT/flow" >/dev/null 2>&1
  P=$(grep -c '^PASS' "$OUT/flow/flow.txt" 2>/dev/null || true); P=${P:-0}
  F=$(grep -c '^FAIL' "$OUT/flow/flow.txt" 2>/dev/null || true); F=${F:-0}
  if [ "$F" = 0 ] && [ "$P" -ge "$MIN_FLOW_PASS" ]; then pass "C3 app flow: $P PASS, 0 FAIL"
  else fail "C3 app flow: $P PASS, $F FAIL"; grep '^FAIL' "$OUT/flow/flow.txt" 2>/dev/null | sed 's/^/     /'; fi
else
  fail "C3 app flow: no Debug app at $APP"
fi

# C4: repro before fix, for every Fix/Verify commit since the tag.
C4=0
subjects() { git log --reverse --format='%H %s' "$TAG..HEAD"; }
touched() { git diff-tree --no-commit-id --name-only -r "$1"; }
while read -r sha kind id rest; do
  id=${id%:}
  case "$kind" in
    Repro|Verify)
      bad=$(touched "$sha" | grep -vE "^StitchTests/BugScan/|^\.goal/(progress|status)\.md$" || true)
      [ -n "$bad" ] && { echo "     $kind $id (${sha:0:7}) touches files outside the test and notes: $(echo $bad)"; C4=1; }
      touched "$sha" | grep "^StitchTests/BugScan/BugScan${id}Tests.swift$" >/dev/null \
        || { echo "     $kind $id (${sha:0:7}) does not add StitchTests/BugScan/BugScan${id}Tests.swift"; C4=1; } ;;
    Fix)
      subjects | awk -v s="$sha" '$1==s{f=1} !f{print}' | grep -E "^[0-9a-f]+ Repro $id:" >/dev/null \
        || { echo "     Fix $id (${sha:0:7}) has no earlier 'Repro $id:' commit"; C4=1; }
      touched "$sha" | grep "^StitchTests/" >/dev/null && { echo "     Fix $id (${sha:0:7}) touches StitchTests"; C4=1; }
      grep -qE "^#* *RED $id([^0-9]|$)" .goal/progress.md || { echo "     no 'RED $id' block in progress.md"; C4=1; } ;;
  esac
done < <(subjects | grep -E "^[0-9a-f]+ (Repro|Fix|Verify) [HM][0-9]+:")
while read -r id status _; do
  case "$status" in
    fixed) git log --format=%s "$TAG..HEAD" | grep -E "^Fix $id:" >/dev/null || { echo "     $id is marked fixed with no 'Fix $id:' commit"; C4=1; } ;;
    already-fixed) git log --format=%s "$TAG..HEAD" | grep -E "^Verify $id:" >/dev/null || { echo "     $id is marked already-fixed with no 'Verify $id:' commit"; C4=1; } ;;
    *) continue ;;
  esac
  # The repro test must still be there, exactly as committed by its Repro/Verify commit.
  t=StitchTests/BugScan/BugScan${id}Tests.swift
  rsha=$(git log --format='%H %s' "$TAG..HEAD" | grep -E "^[0-9a-f]+ (Repro|Verify) $id:" | head -1 | cut -d' ' -f1)
  if [ ! -f "$t" ]; then echo "     $id: $t is gone"; C4=1
  elif [ -n "$rsha" ] && ! git diff --quiet "$rsha" -- "$t"; then echo "     $id: $t changed after its ${rsha:0:7} commit"; C4=1; fi
done < <(grep -E "^[HM][0-9]+ " .goal/status.md)
if [ $C4 = 0 ]; then pass "C4 repro before fix"; else fail "C4 repro before fix (see above)"; fi

# C5: a passing grade for the latest Fix/Verify commit of every fixed or already-fixed bug.
C5=0; GRADED=0
while read -r id status _; do
  case "$status" in fixed|already-fixed) ;; *) continue ;; esac
  latest=$(git log --format='%H %s' "$TAG..HEAD" | grep -E "^[0-9a-f]+ (Fix|Verify) $id:" | head -1 | cut -d' ' -f1)
  g=.goal/grades/$id.md
  if [ -z "$latest" ]; then continue; fi
  if [ ! -f "$g" ]; then echo "     $id: not graded yet"; C5=1; continue; fi
  head -1 "$g" | grep -q "^GRADED $latest" || { echo "     $id: grade is for an older commit"; C5=1; continue; }
  if grep -v '^[[:space:]]*$' "$g" | tail -1 | grep -q "VERDICT: PASS"; then GRADED=$((GRADED+1))
  else echo "     $id: grader says $(grep -v '^[[:space:]]*$' "$g" | tail -1)"; C5=1; fi
done < <(grep -E "^[HM][0-9]+ " .goal/status.md)
if [ $C5 = 0 ]; then pass "C5 grader: $GRADED fix(es) graded PASS"; else fail "C5 grader (see above)"; fi

# C6: nothing left open.
LEFT=$(grep -E "^[HM][0-9]+ (open|verify)( |$)" .goal/status.md | cut -d' ' -f1 | tr '\n' ' ')
BLOCKED=$(grep -E "^[HM][0-9]+ blocked( |$)" .goal/status.md | cut -d' ' -f1 | tr '\n' ' ')
if [ -z "$LEFT" ]; then pass "C6 nothing open (blocked: ${BLOCKED:-none})"; else fail "C6 still open: $LEFT(blocked: ${BLOCKED:-none})"; fi

if [ $FAILED = 0 ]; then echo "ALL CHECKS PASS"; exit 0; else echo "CHECKS FAILING"; exit 1; fi
