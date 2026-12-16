# Build the payload for GitHub's "Create a review for a pull request" endpoint
# from the decisions collected by cdtv-human-code-review.
#
# Inputs (all via jq -n):
#   --arg     commitId   the PR head SHA the review is submitted against
#   --arg     event      APPROVE | COMMENT | REQUEST_CHANGES
#   --arg     note       optional overall note; an empty string omits it
#   --arg     marker     stable pre-rename marker, e.g. "human-code-review:abcdef123456"
#   --argjson total      number of reviewable (non-generated) files in the PR
#   --argjson ignored    optional count of ignored generated files (defaults to 0)
#   --slurpfile decisions  a one-element array holding the decisions array
#
# A decision is:
#   {"index":1,"path":"a.ts","status":"modified","decision":"pass"}
#   {"index":2,"path":"b.ts","status":"added","decision":"comment",
#    "comment":{"body":"...","line":12}}
#   {"index":3,"path":"c.ts","status":"modified","decision":"comment",
#    "comment":{"body":"...","start_line":10,"line":12}}
#
# Line comments go in comments[] (inline). File-level comments have no "line"
# and go into the review body: the create-review endpoint has no file-level
# comment type.

($decisions[0] // []) as $d
| ($ARGS.named.ignored // 0) as $ignored
| ([ $d[] | select(.decision == "pass") ] | length) as $passed
| ([ $d[] | select(.decision == "comment") ] | length) as $commented
| ([ $d[] | select(.decision == "comment" and (.comment.line != null)) ] | length) as $inline
| ([ $d[] | select(.decision == "comment" and (.comment.line == null)) ] | length) as $bodyComments
| ($d | length) as $reviewed

| ([ $d[]
     | select(.decision == "comment" and (.comment.line != null))
     | {
         path: .path,
         line: .comment.line,
         side: "RIGHT",
         body: .comment.body
       }
       + (if .comment.start_line != null
          then { start_line: .comment.start_line, start_side: "RIGHT" }
          else {}
          end)
   ]) as $inlineComments

| ([ $d[]
     | select(.decision == "comment" and (.comment.line == null))
     | { path: .path, body: .comment.body }
   ]) as $fileComments

| (
    "## Human code review — \($reviewed)/\($total) files"
    + (if $ignored > 0 then " (\($ignored) generated ignored)" else "" end)
    + "\n\n"
    + (if $reviewed < $total
       then "**Partial walkthrough:** \($reviewed) of \($total) files reviewed.\n\n"
       else ""
       end)
    + "**Decisions:** \($passed) passed · \($commented) commented "
    + "(\($inline) inline, \($bodyComments) in this review body).\n\n"
    + (if $commented == 0 and $reviewed == $total and $reviewed > 0
       then "All files passed.\n\n"
       else ""
       end)
    + (if ($note | length) > 0 then "\($note)\n\n" else "" end)
    + (if ($fileComments | length) > 0
       then "### File comments\n\n"
            + ([ $fileComments[] | "#### `\(.path)`\n\n\(.body)" ] | join("\n\n"))
            + "\n\n"
       else ""
       end)
    + "<!-- \($marker) -->\n"
  ) as $body

| {
    commit_id: $commitId,
    event: $event,
    body: $body,
    comments: $inlineComments
  }
