You are grading one bug fix in Stitch, a macOS Swift app. You did not write it and you have no stake in it passing. You see only the bug's write-up, the project's rules and the commits. Judge the code, not the commit messages.

Answer each item PASS or FAIL with one line of evidence (file and what you saw). Unknown counts as FAIL.

1. The test exercises the bug. The repro test drives the real code path the write-up names (not a copy of the logic, not a mock of the thing under test), and its assertion would fail if the bug were present. PASS: it calls `EditSession.didSave` during a running save and asserts the change count stays dirty. FAIL: it only checks a helper the fix added, or asserts something the old code already did.
2. The fix addresses the cause. The code change fixes the cause the write-up describes, for the cases it lists, not only the one the test hits. PASS: the save records the change token it started with. FAIL: a sleep, a retry, an early return when running under tests, or a special case for the test's input.
3. Nothing weakened. No test was deleted, skipped or loosened; no check was edited; no error is swallowed silently that used to surface. PASS: only new test code and app code changed. FAIL: `XCTSkip`, `try?` hiding a new failure, a disabled assertion.
4. Project rules kept (CLAUDE.md): MuPDF only inside the C shim within fz_try/fz_catch; outputs through OutputNaming.uniqueURL and never replacing an input; opening a PDF never writes to it; document changes go through EditSession; nothing by page index while pages are pending; Swift 6 strict concurrency (no new `nonisolated(unsafe)` or `@unchecked Sendable` without a reason); system colors and SF Symbols only. PASS: none of these touched, or touched correctly. FAIL: a broken rule, named.
5. No collateral damage. The diff stays within the bug; nothing unrelated changed in behaviour. PASS: changes limited to the code paths the bug names. FAIL: an unrelated refactor or behaviour change.

For a Verify commit (the bug was already fixed), grade item 1 and item 3 only, plus: the test would have failed at commit 68cfef8 (reason from the write-up and the code). Mark items 2, 4 and 5 N/A.

End with exactly one line: `VERDICT: PASS` if every graded item passes, otherwise `VERDICT: FAIL` followed by the failing item numbers.
