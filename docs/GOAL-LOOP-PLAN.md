# Improving Stitch with goal loops

A goal loop keeps working until a check passes. Claude never decides by itself that something is done. Each loop gets a `GOAL.md` that lists pass/fail checks and is never edited once the loop starts. A `check.sh` script runs every check. The loop keeps going until `check.sh` exits 0, or until it runs out of tries.

This plan picks what to loop on, in order, and how each loop proves it's done.

## What's worth looping on

Goal loops suit work with a clear pass/fail check, which makes Stitch's open bug list (`docs/audits/BUG-SCAN.md`) a natural fit. New features like highlights or compress don't have a checkable "done" until we design them together, so they stay out of loops and go through a normal design talk first.

| Order | Loop | Type | Done when | Runner |
|---|---|---|---|---|
| 1 | **Bug scan, High and Medium.** H1, H2, H4, H5, H6, M1–M15. H3, H7 and M7 look fixed already (commits `464dc38`, `8691421`, `fe41b73`). | Bug fix | Each bug has a test that failed before the fix and passes after it. The full suite and app-flow pass. | Ralph, one bug per pass |
| 2 | **Pages panel leftovers.** The cursor and stray text selection after a cancelled drag; nudge tests at 180° and 270°; Escape and ⌘A acting on the pages, not the PDF. | Bug fix + UI | The same as loop 1, plus a screenshot check for the cursor fix. | `/goal` |
| 3 | **Speed.** M11, where opening a document extracts text from up to 200 pages on the main thread, and every page action redrawing all thumbnails. | Performance | Opening a 200-page PDF blocks the main thread for under 100 ms (median of 5 runs). A page action redraws only the thumbnails that changed. Tests stay green. | Ratchet |
| 4 | **Bug scan, Low (L1–L25).** | Bug fix | The same as loop 1. | Ralph, in batches of 3 |

You approve each loop's `GOAL.md` before it runs, then Claude runs it unattended. You only step in at the end, for the screenshot and drag checks a script can't do.

## Loop 1 contract (the template for the others)

```
GOAL: Every open High and Medium bug in docs/audits/BUG-SCAN.md has a
      test that failed before the fix and passes now; nothing else broke.

CRITERIA (all must pass)
| # | Assertion | Proof | Tier |
| 1 | Each bug has a repro test, committed red before its fix | git log shows the test commit before the fix commit; the test failed on the earlier one (output kept in progress.md) | script |
| 2 | Full suite green | scripts/test.sh CODE_SIGN_IDENTITY=- ends "** TEST SUCCEEDED **" | script |
| 3 | App flow still works | -StitchDemo app-flow writes 0 FAIL lines to flow.txt | script |
| 4 | Old tests untouched | git diff --numstat <base> -- StitchTests shows 0 deleted lines | script |
| 5 | CLAUDE.md rules kept (MuPDF only in the shim inside fz_try, outputs through uniqueURL, nothing by page index while pages are pending) | a fresh reviewer agent reads the diff against CLAUDE.md: all PASS | grader |
| 6 | It feels right | Liam tries Save during an edit (H1) and Cancel in the panel (H6) | human, at the end |

KIND: pass/fail
CONSTRAINTS: never edit or delete an existing test; never commit vendor/mupdf;
             never edit the .xcodeproj (edit project.yml instead); one bug per commit.
BOUNDARIES: Stitch/, StitchTests/ (new tests only), docs/audits/BUG-SCAN.md (status column only)
BUDGET: 25 passes, about $5 each; give up on a bug after 3 different approaches fail
BLOCKED: stop and report if a bug can't be reproduced, a fix needs a design
         decision (M15 "may be intended"), or the cert/signing breaks the build
```

## check.sh

One script runs all the script-tier checks. It exits non-zero if any check fails.

```bash
#!/bin/bash
set -euo pipefail
BASE=$(cat .goal/base)                       # commit the loop started from
scripts/test.sh CODE_SIGN_IDENTITY=- 2>&1 | tee .goal/test.log | tail -3
grep -q "TEST SUCCEEDED" .goal/test.log
rm -rf .goal/flow && mkdir -p .goal/flow
build/DerivedData/Build/Products/Debug/Stitch.app/Contents/MacOS/Stitch \
  -StitchDemo app-flow -saveFolder "$PWD/.goal/flow"
! grep -q FAIL .goal/flow/flow.txt
[ "$(git diff --numstat "$BASE" -- StitchTests | awk '{s+=$2} END {print s+0}')" = 0 ]
echo "ALL CHECKS PASS"
```

To stop Claude from weakening the tests, a Claude Code deny rule blocks edits to existing files in `StitchTests/`. New test files are still allowed. The deny rule lives in `.claude/settings.json`, and `check.sh` also checks for deleted test lines (criterion 4).

## How each pass runs (Ralph loop)

```bash
for i in $(seq 1 25); do
  claude -p --permission-mode auto --max-budget-usd 5 < .goal/PROMPT.md
  ./check.sh && grep -q "ALL BUGS DONE" .goal/progress.md && { echo "done at pass $i"; exit 0; }
done; echo "cap reached"; exit 1
```

`PROMPT.md` asks each pass to do this:
1. Read `GOAL.md`, the end of `progress.md` and `git log -5`, then run `./check.sh`.
2. Pick the next open bug and write a test that reproduces it.
3. Run the test and confirm it fails for the right reason, then commit it.
4. Fix the bug and run `./check.sh`. If everything passes, commit the fix and mark the bug fixed in `BUG-SCAN.md`.
5. Add the result to `progress.md`: the bug, what changed, the check output, and anything still failing.

## Before the first run

- **Restore the "Flow Dev" signing certificate,** or keep using `CODE_SIGN_IDENTITY=-` everywhere.
- **Re-check the bug scan.** It's from 2026-11-16, and some bugs may have been fixed by later work. Loop 1's first pass should mark those, not fix them twice.
- **Branch.** Work on a new branch off `sign-and-edit`, not on `sign-and-edit` itself.
- **Decide on M15.** Should Back from Arrange keep page removals? It "may be intended", so it's your decision, not a loop's.
