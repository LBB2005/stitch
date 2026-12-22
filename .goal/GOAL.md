# Loop 1: the bug scan's High and Medium bugs

Locked when the loop starts (tag `goal-loop-1-setup`). Never edit this file, `check.sh`, `GRADER.md`, `PROMPT.md`, `run-loop.sh`, `guard.sh` or any test file that existed at the tag.

```
GOAL: Every open High and Medium bug in docs/audits/BUG-SCAN.md is either
      fixed, with a test that failed before the fix and passes now, or shown
      to be already fixed by a test that passes; nothing else broke.

CRITERIA (all must pass; .goal/check.sh prints one line per criterion)
| #  | Assertion | Proof | Tier |
| C1 | The checks and old tests are untouched | git diff against tag goal-loop-1-lock is empty for the locked files and every StitchTests file that existed at tag goal-loop-1-setup | script |
| C2 | Full suite green | scripts/test.sh CODE_SIGN_IDENTITY=- ends "** TEST SUCCEEDED **" | script |
| C3 | App flow still works | -StitchDemo app-flow: at least 24 PASS lines, no FAIL | script |
| C4 | Repro first, then fix | every "Fix <ID>:" commit follows a "Repro <ID>:" commit that only added the test (StitchTests/BugScan/BugScan<ID>Tests.swift); the fix touches no StitchTests file; progress.md has a "RED <ID>" block with the failing output | script |
| C5 | Each fix is right and keeps CLAUDE.md's rules | a fresh grader (GRADER.md) that sees only the bug's write-up, CLAUDE.md and the two commits says VERDICT: PASS; its file names the commit it graded | grader |
| C6 | Nothing left | .goal/status.md has no line marked open or verify | script |
| H  | It feels right | Liam tries Save during an edit (H1) and Cancel in the menu bar panel (H6) | human, after the loop |

KIND: pass/fail
CONSTRAINTS: never edit or delete a test that existed at the tag, or any locked
             file; never commit vendor/mupdf; never edit the .xcodeproj (project.yml
             only); one bug per pass; no XCTSkip, no disabled tests, no sleeps that
             paper over a race.
BOUNDARIES: Stitch/ (except Stitch/App/DocumentDemo.swift, which is locked),
            StitchTests/BugScan/ (new files), .goal/status.md, .goal/progress.md
BUDGET: 25 passes, $5 each (run-loop.sh enforces); 3 different approaches per
        bug, then mark it blocked with the reason
BLOCKED: mark the bug blocked and move on if it can't be reproduced, if the fix
         needs a product decision, or if a fix would need a locked file changed.
         Stop the whole loop if the build or signing breaks for reasons outside
         the bug.
```

## Conventions

- **Repro commit:** `Repro H1: <what the test shows>`. Adds `StitchTests/BugScan/BugScanH1Tests.swift` (class `BugScanH1Tests`). It may also touch `.goal/progress.md` and `.goal/status.md`, nothing else. Before committing, run only that test and paste its failure lines into progress.md under `RED H1`.
- **Fix commit:** `Fix H1: <what changed>`. Touches `Stitch/` and the two `.goal` notes, never `StitchTests/`. Sets the status line to `fixed`. If the grader fails it, the next fix is another `Fix H1:` commit.
- **Verify commit** (status `verify`): `Verify H3: <what the test shows>`. Adds the repro test, which passes, and sets the status to `already-fixed` with the commit that fixed it. If the test fails, the bug is real: the status becomes `open` and the bug goes through Repro and Fix.
- **Blocked:** set the status to `blocked <reason>` and write the reason in progress.md.

AMENDMENT (2026-12-19, after the first run): check.sh read `git log | grep -q` under pipefail, so in a terminal C4 failed on commits that exist (grep exits early, git dies of SIGPIPE). Fixed without changing what C4 checks; the locked files were re-locked at tag `goal-loop-1-lock`. `goal-loop-1-setup` still marks where the loop's history starts.

AMENDMENT (2026-12-22, Liam approved, for M2): three locked tests in StitchTests/PagePlanTests.swift (PageActionTests.testFailedRebuildUndoesThePageAction, testFailureAfterTwoPageActionsGoesBackToTheShownPages, testFailureAfterUndoRedoesThePageAction) forced a rebuild failure by deleting the original, which is the M2 bug. They now delete the original and the snapshot (`working-0.pdf`), so a rebuild fails both before and after the M2 fix; what they assert is unchanged. Re-locked by moving tag `goal-loop-1-lock` to that commit; its earlier position is tag `goal-loop-1-lock-v1`.
