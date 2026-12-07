#!/usr/bin/env bash
# Decision tests for agent-judge.sh: each case builds fixtures for a fake `gh` (tests/gh), runs the
# judge with JUDGE_PRINT_ONLY=true and checks the decision it logs. Nothing reaches GitHub.
#
#   .github/scripts/tests/test-agent-judge.sh        (run by lint.yml; needs bash and jq)
# shellcheck disable=SC2016 # backticks in single quotes are Markdown, not command substitution
set -euo pipefail

TESTS=$(cd "$(dirname "$0")" && pwd)
JUDGE="$TESTS/../agent-judge.sh"
HEAD=1111111111111111111111111111111111111111
PR=7
pass=0 fail=0

# ---------------------------------------------------------------- base fixtures: a clean, Low-risk PR
base() {
  F=$(mktemp -d)
  jq -n --arg h "$HEAD" '{state: "open", user: {login: "claude[bot]"}, head: {sha: $h, ref: "claude/issue-3",
    repo: {full_name: "o/r"}}, base: {ref: "main"}, draft: false, title: "Fix a bug",
    body: "Fixes #3", labels: [], mergeable: true}' > "$F/pr.json"
  echo '[{"filename": "src/core/format.ts", "patch": "+x"}]' > "$F/files.json"
  # Indices used below: 0 lint, 1 unit-tests, 2 android, 3 review, 4 ios.
  echo '{"jobs": [{"name": "lint", "status": "completed", "conclusion": "success"},
    {"name": "unit-tests", "status": "completed", "conclusion": "success"},
    {"name": "android", "status": "completed", "conclusion": "success"},
    {"name": "review", "status": "completed", "conclusion": "success"},
    {"name": "ios", "status": "completed", "conclusion": "success"}]}' > "$F/jobs.json"
  echo '{"workflow_runs": [{"id": 100, "run_attempt": 1, "status": "completed", "html_url": "u"}]}' > "$F/runs.json"
  echo '{"artifacts": [{"name": "review-1"}]}' > "$F/artifacts.json"
  jq -n --arg h "$HEAD" --argjson p "$PR" \
    '{ok: true, pr: $p, head_sha: $h, risk: "Low", risk_reason: "small", unposted: []}' > "$F/review.json"
}
# set <file> <jq filter>: edit a fixture in place
set_fx() { local t; t=$(mktemp); jq "$2" "$F/$1" > "$t" && mv "$t" "$F/$1"; }
thread() {   # an unresolved blocking finding by claude[bot]
  echo '{"data":{"repository":{"pullRequest":{"reviewThreads":{"nodes":[{"id":"T1","isResolved":false,
    "isOutdated":false,"path":"A.kt","line":3,"comments":{"nodes":[{"author":{"login":"claude",
    "__typename":"Bot"},"body":"**blocker** null deref","pullRequestReview":{"state":"COMMENTED",
    "author":{"login":"claude"}}}]}}]}}}}}' > "$F/threads.json"
}

# The review job's summary comment with the digest of review.json as it is now (review-summary.sh
# writes it), unless the case creates $F/no-digest or a digest.txt to use instead.
add_digest() {
  local d c
  [ -f "$F/review.json" ] && [ ! -f "$F/no-digest" ] || return 0
  if [ -f "$F/digest.txt" ]; then d=$(cat "$F/digest.txt"); else
    d="$HEAD $(if command -v sha256sum >/dev/null; then sha256sum "$F/review.json"; else shasum -a 256 "$F/review.json"; fi | cut -d' ' -f1)"
  fi
  c=$(jq -n --arg d "$d" '{id: 2, user: {login: "github-actions[bot]"}, body: "<!-- claude-pr-review -->\n<!-- review-digest \($d) -->\n# Claude review"}')
  if [ -f "$F/comments.json" ]; then set_fx comments.json ". + [$c]"; else echo "[$c]" > "$F/comments.json"; fi
}

# expect <name> <mode> <regex>: run the judge, match its log against regex
expect() {
  local name=$1 mode=$2 want=$3 log
  add_digest
  log=$(PATH="$TESTS:$PATH" FIXTURES="$F" REPO=o/r OWNER=owner MODE="$mode" MERGE_TOKEN=t \
        JUDGE_PRINT_ONLY=true bash "$JUDGE" "$PR" 2>&1) || { log="$log"$'\n'"(exit $?)"; }
  if grep -qE "$want" <<<"$log"; then
    pass=$((pass + 1)); echo "ok   $name"
  else
    fail=$((fail + 1)); echo "FAIL $name: expected /$want/"; awk '{print "     | " $0}' <<<"$log"
  fi
  rm -rf "$F"
}

base; expect "clean, Low risk: merge" merge 'decision: merged$'
base; expect "clean in comment mode: would merge" comment 'decision: would merge$'
base; expect "clean in fix mode: would merge" fix 'decision: would merge$'
base; echo '{"behind_by": 2}' > "$F/compare.json"
      expect "clean but behind: update branch" merge 'decision: updating branch$'
base; set_fx review.json '.risk = "High"'
      expect "review says High: hand off" merge 'decision: handed off$'
base; echo '[{"filename": "android/app/src/main/AndroidManifest.xml", "patch": "+x"}]' > "$F/files.json"
      expect "manifest touched (path floor): hand off" merge 'decision: handed off$'
base; set_fx jobs.json '.jobs[0].conclusion = "failure"'
      expect "red CI: fix round 1" merge 'decision: fix round started$'
base; set_fx jobs.json '.jobs[0].conclusion = "failure"'
      echo "npm error code ECONNRESET" > "$F/failed.log"
      expect "flaky CI on attempt 1: re-run" merge 'decision: re-running flaky CI$'
base; set_fx jobs.json '.jobs[0].conclusion = "failure"'
      set_fx runs.json '.workflow_runs[0].run_attempt = 2'
      echo "npm error code ECONNRESET" > "$F/failed.log"
      expect "flaky CI on attempt 2: fix round" merge 'decision: fix round started$'
base; thread; expect "open blocking thread: fix round" merge 'decision: fix round started$'
base; thread; set_fx pr.json '.labels = [{"name": "fix-round-3"}]'
      expect "round cap reached: hand off" merge 'decision: handed off$'
base; set_fx review.json '.unposted = [{"severity": "blocker", "path": "A.kt", "line": 1, "body": "x"}]'
      expect "unposted finding counts as open" merge 'decision: fix round started$'
base; set_fx pr.json '.user.login = "dependabot[bot]" | .title = "Bump zod from 3.25.0 to 4.0.0"'
      expect "Dependabot major: hand off" merge 'decision: handed off$'
base; set_fx pr.json '.user.login = "dependabot[bot]" | .title = "Bump nanoid from 0.3.1 to 0.4.0"'
      expect "Dependabot 0.x minor counts as major" merge 'decision: handed off$'
base; set_fx pr.json '.user.login = "dependabot[bot]" | .title = "Bump zod from 3.25.0 to 3.25.1"'
      expect "Dependabot patch, clean: merge" merge 'decision: merged$'
base; thread; echo '[{"filename": ".github/workflows/ci.yml", "patch": "+x"}]' > "$F/files.json"
      expect "workflows touched, not clean: suggest + hand off" merge 'workflow run agent-pr-fix.yml .*reason=suggest'
base; rm "$F/review.json"
      expect "no review artifact: wait" merge 'decision: waiting: review unavailable$'
base; set_fx review.json '.head_sha = "2222222222222222222222222222222222222222"'
      expect "review for another head: wait" merge 'decision: waiting: review unavailable$'
base; rm "$F/review.json"; echo '[{"filename": ".github/workflows/ci.yml", "patch": "+x"}]' > "$F/files.json"
      expect "no review, workflows touched: hand off" merge 'decision: handed off$'
base; jq -n --arg h "$HEAD" '[{user: {login: "owner"}, state: "CHANGES_REQUESTED", commit_id: $h}]' > "$F/reviews.json"
      expect "owner requested changes on head: leave to fix agent" merge 'owner requested changes on this commit'
base; set_fx pr.json '.labels = [{"name": "hold"}]'
      expect "hold label: do nothing" merge 'labeled hold/needs-human'
base; set_fx pr.json '.user.login = "someone"'
      expect "outsider's PR: out of scope" merge 'out of scope'
base; set_fx jobs.json '.jobs[1].status = "in_progress" | .jobs[1].conclusion = null'
      expect "CI still running: wait" merge 'CI not finished'
base; seq 1 10 | jq -s 'map({number: .})' > "$F/merged.json"
      printf '%s\n' '[{"id": 1, "user": {"login": "github-actions[bot]"}, "body": "<!-- claude-judge -->\n<!-- judge-state {\"key\":\"x\",\"action\":\"merged\"} -->"}]' > "$F/comments.json"
      expect "24 h merge cap reached: hand off" merge 'decision: handed off$'
for job in 0:lint 1:unit-tests 2:android 4:ios; do
  i=${job%%:*} n=${job#*:}
  base; set_fx jobs.json ".jobs[$i].conclusion = \"failure\""
        expect "$n failed: fix round" merge 'decision: fix round started$'
  base; set_fx jobs.json ".jobs[$i].status = \"in_progress\" | .jobs[$i].conclusion = null"
        expect "$n still running: wait" merge 'CI not finished'
  base; set_fx jobs.json ".jobs |= map(select(.name != \"$n\"))"
        expect "$n missing: wait" merge 'CI not finished'
done
base; set_fx jobs.json '.jobs[2].conclusion = "skipped"'
      expect "android skipped (not success): fix round" merge 'decision: fix round started$'

# The review result must come from the review job: job succeeded and digest in its comment matches.
base; set_fx jobs.json '.jobs[3].conclusion = "failure"'
      expect "review job failed: wait" merge 'decision: waiting: review unavailable$'
base; touch "$F/no-digest"
      expect "no digest in the review comment: wait" merge 'decision: waiting: review unavailable$'
base; echo "$HEAD 0000000000000000000000000000000000000000000000000000000000000000" > "$F/digest.txt"
      expect "artifact doesn't match the digest (forged): wait" merge "doesn't match the digest"
base; echo "2222222222222222222222222222222222222222 $( (sha256sum "$F/review.json" 2>/dev/null || shasum -a 256 "$F/review.json") | cut -d' ' -f1)" > "$F/digest.txt"
      expect "digest for another head: wait" merge "doesn't match the digest"
base; jq -n '[{id: 9, user: {login: "someone"}, body: "<!-- claude-pr-review -->\n<!-- review-digest x y -->"}]' > "$F/comments.json"
      touch "$F/no-digest"
      expect "digest posted by an outsider: wait" merge 'decision: waiting: review unavailable$'

# Merge cap (default 4 per 24 h).
merged_by_loop() {   # <n>: n PRs merged in the last 24 h, each with a "merged" judge state
  seq 1 "$1" | jq -s 'map({number: .})' > "$F/merged.json"
  printf '%s\n' '[{"id": 1, "user": {"login": "github-actions[bot]"}, "body": "<!-- claude-judge -->\n<!-- judge-state {\"key\":\"x\",\"action\":\"merged\"} -->"}]' > "$F/comments.json"
}
base; merged_by_loop 4; expect "4 loop merges in 24 h: hand off" merge 'decision: handed off$'
base; merged_by_loop 3; expect "3 loop merges in 24 h: merge" merge 'decision: merged$'

# Supply chain and native surface: dependencies, lockfiles, native code and config are High risk.
files() { printf '%s' "$1" > "$F/files.json"; }
high() {   # <name> <files json>
  base; files "$2"; expect "$1: hand off" merge 'decision: handed off$'
}
merges() {   # <name> <files json>
  base; files "$2"; expect "$1: merge" merge 'decision: merged$'
}
high "package.json adds a dependency" '[{"filename": "package.json", "patch": "+    \"left-pad\": \"^1.3.0\","}]'
high "package.json changes version" '[{"filename": "package.json", "patch": "-  \"version\": \"1.0.0\",\n+  \"version\": \"1.1.0\","}]'
merges "package.json script change only" '[{"filename": "package.json", "patch": "+    \"e2e\": \"maestro test .maestro\","}]'
high "lockfile changed by an agent" '[{"filename": "package-lock.json", "patch": "+x"}]'
base; files '[{"filename": "package.json", "patch": "-    \"zod\": \"3.25.0\",\n+    \"zod\": \"3.25.1\","}, {"filename": "package-lock.json", "patch": "+x"}]'
      set_fx pr.json '.user.login = "dependabot[bot]" | .title = "Bump zod from 3.25.0 to 3.25.1"'
      expect "package.json + lockfile by Dependabot (patch): merge" merge 'decision: merged$'
high "native iOS code" '[{"filename": "ios/RNAgentTemplate/AppDelegate.swift", "patch": "+x"}]'
high "native Android code" '[{"filename": "android/app/src/main/java/com/x/MainActivity.kt", "patch": "+x"}]'
high "Info.plist" '[{"filename": "ios/RNAgentTemplate/Info.plist", "patch": "+x"}]'
high "privacy manifest" '[{"filename": "ios/RNAgentTemplate/PrivacyInfo.xcprivacy", "patch": "+x"}]'
high "Xcode project" '[{"filename": "ios/RNAgentTemplate.xcodeproj/project.pbxproj", "patch": "+x"}]'
high "Podfile" '[{"filename": "ios/Podfile", "patch": "+x"}]'
high "Gradle wrapper" '[{"filename": "android/gradle/wrapper/gradle-wrapper.properties", "patch": "+x"}]'
high "gradle.properties" '[{"filename": "android/gradle.properties", "patch": "+newArchEnabled=false"}]'
high "app build.gradle adds a dependency" '[{"filename": "android/app/build.gradle", "patch": "+    implementation(\"com.x:y:1.0\")"}]'
high "app build.gradle changes versionCode" '[{"filename": "android/app/build.gradle", "patch": "+        versionCode 2"}]'
merges "app build.gradle other change" '[{"filename": "android/app/build.gradle", "patch": "+        minSdkVersion 26"}]'
high "metro config" '[{"filename": "metro.config.js", "patch": "+x"}]'
high "fastlane" '[{"filename": "ios/fastlane/Fastfile", "patch": "+x"}]'
high "patch-package patch" '[{"filename": "patches/react-native+0.88.2.patch", "patch": "+x"}]'
high ".npmrc" '[{"filename": ".npmrc", "patch": "+registry=https://x"}]'
merges "plain TS change" '[{"filename": "src/data/notesRepository.ts", "patch": "+x"}]'

# Quality gates: fewer tests, deleted test files, skipped or focused tests, large changes.
high "an it() removed" '[{"filename": "__tests__/a.test.ts", "patch": "-  it(\"works\", () => {})"}]'
merges "an it() renamed (one out, one in)" '[{"filename": "__tests__/a.test.ts", "patch": "-  it(\"a\", () => {})\n+  it(\"b\", () => {})"}]'
high "a test() removed in a colocated test" '[{"filename": "src/core/result.test.ts", "patch": "-test(\"x\", () => {})"}]'
high "test file deleted" '[{"filename": "__tests__/a.test.ts", "status": "removed"}]'
high "Maestro flow deleted" '[{"filename": ".maestro/notes.yaml", "status": "removed"}]'
high "it.skip added" '[{"filename": "__tests__/a.test.ts", "patch": "+  it.skip(\"flaky\", () => {})"}]'
high "describe.only added" '[{"filename": "__tests__/a.test.ts", "patch": "+describe.only(\"x\", () => {})"}]'
high "xit added" '[{"filename": "__tests__/a.test.ts", "patch": "+  xit(\"x\", () => {})"}]'
high "optional Maestro step" '[{"filename": ".maestro/notes.yaml", "patch": "+    optional: true"}]'
high "450 changed lines" '[{"filename": "src/core/a.ts", "additions": 300, "deletions": 150, "patch": "+x"}]'
merges "large change in tests only" '[{"filename": "src/core/a.ts", "additions": 100, "deletions": 50, "patch": "+x"},
              {"filename": "__tests__/a.test.ts", "additions": 600, "deletions": 0, "patch": "+x"}]'
base; files '[{"filename": "src/core/a.ts", "additions": 300, "deletions": 150, "patch": "+x"}]'
      expect "large change listed in the facts" merge 'large change: 450 lines outside tests'

# Dependabot: no fix rounds.
base; set_fx pr.json '.user.login = "dependabot[bot]" | .title = "Bump zod from 3.25.0 to 3.25.1"'
      set_fx jobs.json '.jobs[0].conclusion = "failure"'
      expect "Dependabot patch, red CI: hand off without a round" merge 'decision: handed off$'

# UI-test gap (ui-test-gap.sh): a UI change without a Maestro flow is an open finding.
GAP_TEXT='UI code changed without an end-to-end test: add or update a Maestro flow in .maestro/ (see CLAUDE.md, UI tests)'
base; files '[{"filename": "src/features/notes/NotesScreen.tsx", "patch": "+x"}]'
      expect "ui change without a flow: fix round" merge 'decision: fix round started$'
base; files '[{"filename": "src/features/notes/NotesScreen.tsx", "patch": "+x"}]'
      expect "ui gap listed in the facts" merge 'blocker `.maestro:file` UI code changed without an end-to-end test'
merges "ui change with a flow" '[{"filename": "src/features/notes/NotesScreen.tsx", "patch": "+x"},
             {"filename": ".maestro/notes.yaml", "patch": "+x"}]'
merges "hook-only change" '[{"filename": "src/features/notes/useNotes.ts", "patch": "+x"}]'
merges "theme-only change" '[{"filename": "src/theme/colors.tsx", "patch": "+x"}]'
base; files '[{"filename": "App.tsx", "patch": "+x"}]'
      set_fx pr.json '.labels = [{"name": "fix-round-3"}]'
      expect "ui gap after 3 rounds: hand off" merge 'decision: handed off$'

# Device infrastructure failures (emulator, simulator, Maestro driver) are flaky: one free re-run.
device_flaky() {   # <name> <job index> <log line>
  base; set_fx jobs.json ".jobs[$2].conclusion = \"failure\""
  printf '%s\n' "$3" > "$F/failed.log"
  expect "$1" merge 'decision: re-running flaky CI$'
}
device_flaky "emulator boot timeout: re-run" 2 "Timeout waiting for emulator to boot."
device_flaky "adb device offline: re-run" 2 "adb: error: device offline"
device_flaky "simulator boot failure: re-run" 4 "Unable to boot device in current state: Booted"
device_flaky "Maestro driver: re-run" 4 "Failed to connect to the XCTest server"
device_flaky "CocoaPods CDN: re-run" 4 "CDN: trunk URL couldn't be downloaded: https://cdn.cocoapods.org/"
device_flaky "npm network: re-run" 1 "npm error code ETIMEDOUT"
base; set_fx jobs.json '.jobs[4].conclusion = "cancelled"'
      expect "ios cancelled (no runner) on attempt 1: re-run" merge 'decision: re-running flaky CI$'
base; set_fx jobs.json '.jobs[4].conclusion = "cancelled"'
      set_fx runs.json '.workflow_runs[0].run_attempt = 2'
      expect "ios cancelled on attempt 2: fix round" merge 'decision: fix round started$'
base; set_fx jobs.json '.jobs[2].conclusion = "failure"'
      set_fx runs.json '.workflow_runs[0].run_attempt = 2'
      echo "Timeout waiting for emulator to boot." > "$F/failed.log"
      expect "emulator failure on attempt 2: fix round" merge 'decision: fix round started$'
base; set_fx jobs.json '.jobs[2].conclusion = "failure"'
      printf '%s\n' "Running flow notes" "Assert that \"Buy milk\" is visible... FAILED" \
        "Assertion is false: \"Buy milk\" is visible" > "$F/failed.log"
      expect "Maestro assertion failure is not flaky: fix round" merge 'decision: fix round started$'
base; set_fx jobs.json '.jobs[1].conclusion = "failure"'
      printf '%s\n' "FAIL __tests__/result.test.ts" "  ● Result › maps" "Tests: 1 failed, 9 passed" > "$F/failed.log"
      expect "Jest failure is not flaky: fix round" merge 'decision: fix round started$'

# ui-test-gap.sh directly: stdin (PR files) -> JSON findings.
GAP="$TESTS/../ui-test-gap.sh"
gap_case() {   # <name> <files json> <expected compact output>
  local got
  got=$(printf '%s' "$2" | "$GAP" | jq -c .) || got="(exit $?)"
  if [ "$got" = "$3" ]; then pass=$((pass + 1)); echo "ok   $1"
  else fail=$((fail + 1)); echo "FAIL $1: expected $3, got $got"; fi
}
GAP_FINDING=$(jq -cn --arg b "$GAP_TEXT" '[{severity: "blocker", path: ".maestro", line: null, body: $b}]')
gap_case "gap script: screen change alone" '[{"filename": "src/features/notes/NotesScreen.tsx"}]' "$GAP_FINDING"
gap_case "gap script: App.tsx alone" '[{"filename": "App.tsx"}]' "$GAP_FINDING"
gap_case "gap script: component change alone" '[{"filename": "src/components/Button.tsx"}]' "$GAP_FINDING"
gap_case "gap script: screen change + flow" \
  '[{"filename": "src/features/notes/NotesScreen.tsx"}, {"filename": ".maestro/notes.yaml"}]' '[]'
gap_case "gap script: theme and hooks only" \
  '[{"filename": "src/theme/ThemeProvider.tsx"}, {"filename": "src/features/notes/useNotes.ts"}]' '[]'
gap_case "gap script: tests and stories aren't UI" \
  '[{"filename": "src/features/notes/NotesScreen.test.tsx"}, {"filename": "src/features/notes/__tests__/X.tsx"}, {"filename": "src/components/Button.stories.tsx"}]' '[]'
gap_case "gap script: tsx outside src" '[{"filename": "__tests__/App.test.tsx"}]' '[]'
gap_case "gap script: no files" '[]' '[]'
gap_case "gap script: removed screen only" '[{"filename": "src/features/notes/NotesScreen.tsx", "status": "removed"}]' '[]'
gap_case "gap script: screen change + removed flow" \
  '[{"filename": "src/features/notes/NotesScreen.tsx", "status": "modified"}, {"filename": ".maestro/notes.yaml", "status": "removed"}]' "$GAP_FINDING"
gap_case "gap script: screen change + added flow" \
  '[{"filename": "src/features/notes/NotesScreen.tsx", "status": "modified"}, {"filename": ".maestro/new.yaml", "status": "added"}]' '[]'
base; expect "mode off: nothing" off "mode 'off': nothing to do"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
