You are one pass of a goal loop fixing Stitch's known bugs. Do ONE bug this pass, then stop.

Read first, in this order:
1. `.goal/GOAL.md`: the contract and conventions. It is locked; so are `check.sh`, `GRADER.md`, `run-loop.sh`, `guard.sh`, `.claude/settings.json`, `Stitch/App/DocumentDemo.swift`, and every test file that existed before the loop. A hook blocks edits to them. Don't try to get around it with Bash.
2. `CLAUDE.md`: the project's rules. They bind every fix.
3. The last ~60 lines of `.goal/progress.md`, `.goal/status.md`, and `git log --oneline -8`.

Then pick the bug:
- If the newest grade in `.goal/grades/` for a bug marked fixed says VERDICT: FAIL, fix what the grader found first (a new `Fix <ID>:` commit).
- Else if the last pass left a bug half done (a `Repro` commit with no `Fix`), finish it.
- Else take the first `verify` line, then the first `open` line, in file order.

For that bug:
1. Read its section in `docs/audits/BUG-SCAN.md`. Line numbers there are from commit 68cfef8 and have moved; find the code by name.
2. Write `StitchTests/BugScan/BugScan<ID>Tests.swift` (class `BugScan<ID>Tests`): a test that shows the bug through real code paths, not a copy of the logic. Hosted tests in the app are fine; see the existing tests for fixtures and helpers.
3. Run only it: `scripts/test.sh CODE_SIGN_IDENTITY=- -only-testing:StitchTests/BugScan<ID>Tests` (Bash timeout 600000).
   - `verify` bug and the test PASSES: the bug is gone. Set its status line to `already-fixed (fixed by <commit>)`, add a progress entry, commit `Verify <ID>: <what the test shows>`. Done for this pass.
   - The test FAILS for the reason the bug describes: append a `RED <ID>` heading to progress.md with the failure lines, set a `verify` status to `open`, and commit the test, progress.md and status.md as `Repro <ID>: <what the test shows>`.
   - It fails for some other reason (compile error, wrong fixture): fix the test, not the app, and run it again.
   - You can't make it reproduce after 3 honest tries: set status `blocked <reason>`, log it, commit `.goal` notes only as `Notes <ID>: blocked`, stop.
4. Fix the app code under `Stitch/` (never `StitchTests/`). Smallest fix that addresses the cause the bug write-up describes; no sleeps, no skips, no special-casing the test. Keep CLAUDE.md's rules: MuPDF only in the C shim inside fz_try/fz_catch, outputs through OutputNaming.uniqueURL, opening never writes the original, changes through EditSession, nothing by page index while pages are pending, Swift 6 strict concurrency, system colors and SF Symbols only.
5. Run the bug's test again until it passes, then run `.goal/check.sh` (Bash timeout 600000; it takes several minutes). C2 and C3 must PASS; C5 and C6 will still fail until the grader and the other bugs are done, which is expected.
   - If C2 or C3 fails, your fix broke something: fix that. After 3 different approaches that each fail, revert your uncommitted fix (`git checkout -- Stitch`), set status `blocked <reason>`, paste the repro test's source into progress.md, `git rm` the red test so the suite is green again, commit as `Notes <ID>: blocked`, stop.
6. Set the status line to `fixed`, and commit the code plus `.goal/status.md` and `.goal/progress.md` as `Fix <ID>: <what changed>`.

Progress entry (append to `.goal/progress.md`, always, even when blocked):
```
## Pass: <ID> <verified | fixed | blocked | regrade fix>
- Changed: <files and one line why>
- Test: <test name> red -> green (or: passed, already fixed)
- check.sh: <the PASS/FAIL lines>
- Next: <anything the next pass should know>
```

Never: edit locked files, delete or weaken tests, commit `vendor/mupdf` (it always shows as modified; leave it), edit the .xcodeproj, push, merge, or switch branches. Commit with `git add` on named paths, never `git add -A`.
