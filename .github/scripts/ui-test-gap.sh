#!/usr/bin/env bash
# The UI-test gap rule, shared by agent-judge.sh and agent-pr-fix.yml so the two can't drift: a PR
# that changes UI code (a .tsx file under src/, except src/theme/, or App.tsx) without changing any
# Maestro flow under .maestro/ gets one blocking finding.
#
#   gh api --paginate "repos/$REPO/pulls/$PR/files" --jq '.[] | {filename}' | jq -s . | ui-test-gap.sh
#
# stdin: JSON array of PR files (objects with `filename` and optionally `status`; "removed" files don't count). stdout: JSON array of findings in
# review.json's `unposted` shape ({severity, path, line, body}): one finding, or []. Exit 0 either way.
# Tests and stories (*.test.tsx, __tests__/, *.stories.tsx) aren't UI code.
# shellcheck disable=SC2016 # backticks in single quotes are Markdown, not command substitution
set -euo pipefail

BODY='UI code changed without an end-to-end test: add or update a Maestro flow in .maestro/ (see CLAUDE.md, UI tests)'

jq -c --arg body "$BODY" '
  def is_ui: (. == "App.tsx")
    or (startswith("src/") and test("\\.tsx$")
        and (test("^src/theme/|(^|/)__tests__/|\\.(test|spec|stories)\\.tsx$") | not));
  map(select((.status // "modified") != "removed")) as $live
  | if any($live[]; .filename | is_ui)
     and (any($live[]; .filename | startswith(".maestro/")) | not)
  then [{severity: "blocker", path: ".maestro", line: null, body: $body}]
  else [] end'
