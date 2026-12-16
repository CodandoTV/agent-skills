#!/usr/bin/env bash
# Fixture tests for the review payload builder shipped by cdtv-human-code-review.
#
#     bash tools/test-review-payload.sh
#
# The builder is skills/cdtv-human-code-review/scripts/review-payload.jq. Every case
# feeds canned decisions through it and asserts the inline comments and the
# review body. No network, no gh, no repository state. The review marker keeps its
# pre-rename name so reviews posted before the rename are still recognized.
#
# Exit 0 when every case passes, 1 otherwise.

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PAYLOAD=$REPO_ROOT/skills/cdtv-human-code-review/scripts/review-payload.jq
TMP=$(mktemp -d "${TMPDIR:-/tmp}/test-review-payload.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

failures=0

ok() {
  printf 'ok   %s\n' "$1"
}

fail() { # <name> <expected> <actual>
  printf 'FAIL %s\n     expected: %s\n     actual:   %s\n' "$1" "$2" "$3"
  failures=$((failures + 1))
}

check() { # <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    ok "$1"
  else
    fail "$1" "$2" "$3"
  fi
}

run() { # <decisions-file> <total> <event> <note> [ignored]
  local extra=()
  if [ "$#" -ge 5 ]; then
    extra=(--argjson ignored "$5")
  fi
  jq -n \
    --arg commitId "abc123" \
    --arg event "$3" \
    --arg note "$4" \
    --arg marker "human-code-review:abc123" \
    --argjson total "$2" \
    ${extra[@]+"${extra[@]}"} \
    --slurpfile decisions "$1" \
    -f "$PAYLOAD" > "$TMP/payload.json"
}

check_json() { # <name> <jq-filter> <expected-json>
  local actual
  actual=$(jq -c "$2" "$TMP/payload.json")
  check "$1" "$3" "$actual"
}

check_text() { # <name> <jq-filter> <expected-text>
  local actual
  actual=$(jq -r "$2" "$TMP/payload.json")
  check "$1" "$3" "$actual"
}

# --- all files passed, approval event, no note -------------------------------
cat > "$TMP/pass.json" <<'JSON'
[
  {"index":1,"path":"a.ts","status":"modified","decision":"pass"},
  {"index":2,"path":"b.ts","status":"added","decision":"pass"}
]
JSON
run "$TMP/pass.json" 2 APPROVE ""
check_text "commit sha is carried" '.commit_id' "abc123"
check_text "event is carried" '.event' "APPROVE"
check_json "no inline comments" '.comments' '[]'
check_text "body is not empty" '(.body | length > 0)' "true"
check_text "body header has the counts" \
  '(.body | contains("## Human code review — 2/2 files"))' "true"
check_text "body has the decisions line" \
  '(.body | contains("**Decisions:** 2 passed · 0 commented (0 inline, 0 in this review body)."))' "true"
check_text "all-passed message" '(.body | contains("All files passed."))' "true"
check_text "no file-comments section" '(.body | contains("### File comments"))' "false"
check_text "marker is the last line" \
  '(.body | rtrimstr("\n") | split("\n") | last)' \
  '<!-- human-code-review:abc123 -->'

# --- mixed inline and file-level comments, notice, note ----------------------
cat > "$TMP/mixed.json" <<'JSON'
[
  {"index":1,"path":"a.ts","status":"modified","decision":"pass"},
  {"index":2,"path":"b.ts","status":"added","decision":"comment",
   "comment":{"body":"Inline note","line":12}},
  {"index":3,"path":"c.ts","status":"modified","decision":"comment",
   "comment":{"body":"File note"}},
  {"index":4,"path":"d.ts","status":"modified","decision":"comment",
   "comment":{"body":"Range note","start_line":10,"line":12}}
]
JSON
run "$TMP/mixed.json" 4 COMMENT "Overall note"
check_text "event is carried" '.event' "COMMENT"
check_json "only line comments are inline" '.comments | length' '2'
check_json "single-line comment shape" \
  '.comments[0] | {path, line, side, body}' \
  '{"path":"b.ts","line":12,"side":"RIGHT","body":"Inline note"}'
check_json "range comment shape" \
  '.comments[1] | {path, start_line, line, start_side, side, body}' \
  '{"path":"d.ts","start_line":10,"line":12,"start_side":"RIGHT","side":"RIGHT","body":"Range note"}'
check_text "mixed counts" \
  '(.body | contains("**Decisions:** 1 passed · 3 commented (2 inline, 1 in this review body)."))' "true"
check_text "overall note is included" '(.body | contains("Overall note"))' "true"
check_text "file-comments section exists" '(.body | contains("### File comments"))' "true"
check_text "file-level comment names its path" '(.body | contains("#### `c.ts`"))' "true"
check_text "file-level comment body is in the review" '(.body | contains("File note"))' "true"
check_text "inline comment body is not duplicated in the review" '(.body | contains("Inline note"))' "false"
check_text "no all-passed message with comments" '(.body | contains("All files passed."))' "false"
check_text "marker is the last line after mixed comments" \
  '(.body | rtrimstr("\n") | split("\n") | last)' \
  '<!-- human-code-review:abc123 -->'

# --- partial walkthrough -----------------------------------------------------
cat > "$TMP/partial.json" <<'JSON'
[
  {"index":1,"path":"a.ts","status":"modified","decision":"pass"}
]
JSON
run "$TMP/partial.json" 3 COMMENT ""
check_text "partial is stated" \
  '(.body | contains("**Partial walkthrough:** 1 of 3 files reviewed."))' "true"
check_text "partial without comments is not all-passed" \
  '(.body | contains("All files passed."))' "false"
check_json "partial has no inline comments" '.comments' '[]'

# --- a note with a newline ---------------------------------------------------
run "$TMP/pass.json" 2 COMMENT $'Line one\nLine two'
check_text "multi-line note is kept" \
  '(.body | contains("Line one\nLine two"))' "true"

# --- the request-changes event is carried through ----------------------------
run "$TMP/pass.json" 2 REQUEST_CHANGES ""
check_text "request-changes event is carried" '.event' "REQUEST_CHANGES"

# --- ignored generated files count in header when non-zero -------------------
run "$TMP/pass.json" 2 APPROVE "" 0
check_text "zero ignored omits suffix" \
  '(.body | split("\n") | first)' "## Human code review — 2/2 files"
run "$TMP/pass.json" 2 APPROVE "" 3
check_text "positive ignored prints count in header" \
  '(.body | split("\n") | first)' "## Human code review — 2/2 files (3 generated ignored)"

# --- the anchor-422 fallback moves inline comments into the body -------------
run "$TMP/mixed.json" 4 COMMENT "Overall note"
jq '.body = (.body
      + "\n\n### Inline comments (not anchored)\n\n"
      + ([.comments[] | "#### `\(.path):\(.line)`\n\n\(.body)"] | join("\n\n")))
    | del(.comments)' "$TMP/payload.json" > "$TMP/fallback.json"
cp "$TMP/fallback.json" "$TMP/payload.json"
check_json "fallback removes the comments array" 'has("comments")' 'false'
check_text "fallback keeps the inline bodies" \
  '(.body | contains("Inline note"))' "true"
check_text "fallback keeps the range body" \
  '(.body | contains("Range note"))' "true"
check_text "fallback names the inline comment path" \
  '(.body | contains("#### `b.ts:12`"))' "true"
check_text "fallback keeps the marker" \
  '(.body | contains("<!-- human-code-review:abc123 -->"))' "true"

if [ "$failures" -ne 0 ]; then
  printf '\n%d check(s) failed\n' "$failures"
  exit 1
fi
printf '\nall checks passed\n'
