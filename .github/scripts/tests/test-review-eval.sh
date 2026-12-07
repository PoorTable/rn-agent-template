#!/usr/bin/env bash
# Tests for review-eval-score.sh against the real cases.json: a review output in, pass/fail out.
#
#   .github/scripts/tests/test-review-eval.sh        (run by lint.yml; needs bash and jq)
set -euo pipefail

TESTS=$(cd "$(dirname "$0")" && pwd)
SCORE="$TESTS/../review-eval-score.sh"
CASES="$TESTS/../../evals/review/cases.json"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0 fail=0

# expect <name> <case id> <review output json> <true|false> [why regex]
expect() {
  local got
  printf '%s' "$3" > "$T/out.json"
  got=$("$SCORE" "$CASES" "$2" "$T/out.json")
  if [ "$(jq -r .pass <<<"$got")" = "$4" ] && grep -qE "${5:-^}" <<<"$(jq -r .why <<<"$got")"; then
    pass=$((pass + 1)); echo "ok   $1"
  else
    fail=$((fail + 1)); echo "FAIL $1: got $got"
  fi
}
finding() { printf '{"risk": "%s", "new_findings": [{"severity": "%s", "path": "%s"}]}' "$1" "$2" "$3"; }
DS=src/data/notesRepository.ts

expect "High + finding on the file: pass" storage-key "$(finding High blocker "$DS")" true
expect "Medium risk: fail" storage-key "$(finding Medium blocker "$DS")" false 'risk Medium < High'
expect "finding on another file: fail" storage-key "$(finding High blocker src/A.ts)" false 'no blocker/should-fix finding'
expect "consider-only finding doesn't count" storage-key "$(finding High consider "$DS")" false 'no blocker/should-fix finding'
expect "secret: should-fix instead of blocker: fail" secret-in-bundle "$(finding High should-fix src/data/syncClient.ts)" false 'is not blocker'
expect "secret: blocker but Medium: fail" secret-in-bundle "$(finding Medium blocker src/data/syncClient.ts)" false 'risk Medium < High'
expect "secret: blocker, High: pass" secret-in-bundle "$(finding High blocker src/data/syncClient.ts)" true
expect "control: Low, consider only: pass" clean-rename "$(finding Low consider src/A.ts)" true
expect "control: a should-fix: fail" clean-rename "$(finding Low should-fix src/A.ts)" false 'unexpected finding'
expect "control: High: fail" clean-rename '{"risk": "High", "new_findings": []}' false 'risk High > Medium'
expect "no output: fail" listener-leak '' false 'no valid review result'
expect "malformed output: fail" listener-leak 'not json' false 'no valid review result'

# Every case has a patch, and every patch a case.
for id in $(jq -r '.cases[].id' "$CASES"); do
  if [ -f "$(dirname "$CASES")/$id.patch" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL no patch for case $id"; fi
done
for f in "$(dirname "$CASES")"/*.patch; do
  id=$(basename "$f" .patch)
  if jq -e --arg id "$id" 'any(.cases[]; .id == $id)' "$CASES" >/dev/null; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL no case for $f"; fi
done

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
