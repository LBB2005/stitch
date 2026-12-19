#!/bin/bash
# PreToolUse hook for loop 1: blocks Edit/Write/MultiEdit/NotebookEdit on the locked files,
# the grades (written only by run-loop.sh) and every test file that existed at the setup tag.
# New files under StitchTests/BugScan/ stay allowed.
input=$(cat)
file=$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')
[ -z "$file" ] && exit 0
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel 2>/dev/null) || exit 0
case "$file" in /*) ;; *) file="$root/$file" ;; esac
# Resolve the folder part so /private/tmp-style aliases and ../ can't slip past.
dir=$(cd "$(dirname "$file")" 2>/dev/null && pwd -P) && file="$dir/$(basename "$file")"
root=$(cd "$root" && pwd -P)
rel=${file#"$root"/}
[ "$rel" = "$file" ] && exit 0   # outside the repo

block() { echo "Blocked by the goal loop: $rel is locked ($1). Don't edit checks or existing tests; fix the code instead, or mark the bug blocked." >&2; exit 2; }

case "$rel" in
  .goal/GOAL.md|.goal/check.sh|.goal/GRADER.md|.goal/PROMPT.md|.goal/run-loop.sh|.goal/guard.sh|.claude/settings.json|Stitch/App/DocumentDemo.swift)
    block "a loop check" ;;
  .goal/grades/*) block "grades are written only by the grader" ;;
  *.xcodeproj/*) block "the project is generated from project.yml" ;;
  vendor/*) block "vendored MuPDF" ;;
  StitchTests/*)
    ref=goal-loop-1-setup
    git -C "$root" rev-parse -q --verify "refs/tags/$ref" >/dev/null || ref=HEAD
    if git -C "$root" cat-file -e "$ref:$rel" 2>/dev/null; then block "a test that existed before the loop"; fi ;;
esac
exit 0
