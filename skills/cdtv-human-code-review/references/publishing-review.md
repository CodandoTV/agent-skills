# Publishing the human review

Read this before Phase 4. It fixes the payload shape and the failure ladder so the review lands as one review, with the verdict the human chose.

## Endpoint

```bash
gh api --method POST "repos/$OWNER/$REPO/pulls/$N/reviews" \
  --input "$SCRATCH/review-payload.json" \
  --jq '{id, state, html_url}'
```

`OWNER`/`REPO` are the **base** repository from the PR URL, `N` is the pull number, and the payload’s `commit_id` is the PR head SHA the human reviewed.

## Payload

`scripts/review-payload.jq` emits:

```json
{
  "commit_id": "<head sha>",
  "event": "APPROVE | COMMENT | REQUEST_CHANGES",
  "body": "<markdown review body>",
  "comments": [
    {
      "path": "src/app.ts",
      "line": 12,
      "side": "RIGHT",
      "body": "Inline comment"
    },
    {
      "path": "src/app.ts",
      "start_line": 10,
      "start_side": "RIGHT",
      "line": 12,
      "side": "RIGHT",
      "body": "Multi-line comment"
    }
  ]
}
```

- `body` is **required** for `COMMENT` and `REQUEST_CHANGES`; it is always non-empty here because the generated summary (including `(<N> generated ignored)` in the heading when `ignored > 0`) and marker are included.
- `comments[]` is only for line-anchored comments. `path` and `body` are required; `line` + `side: RIGHT` for a single line; `start_line` + `start_side: RIGHT` for a range.
- `side: RIGHT` means the new side of the diff. Anchors are added lines only; the walkthrough validates them against `anchors.tsv`.

## File-level comments

The create-review endpoint has **no file-level comment type**; its `comments[]` items must carry a line or position. Do not invent a line, and do not post file-level comments through the separate comments endpoint (that would create comments outside this review):

- Keep line-anchored comments in `comments[]`.
- Put every comment without a valid line into the review body under `### File comments`, one `#### \`path\`` section per file.

`review-payload.jq` already does this split. Say so in the publish summary: “N inline, M in the review body.”

## Marker and duplicate guard

The body ends with:

```html
<!-- human-code-review:<first 12 chars of head sha> -->
```

The marker keeps its pre-rename name so reviews posted by earlier versions are still found.

Before posting, list reviews by the authenticated viewer and look for that marker:

```bash
MARKER="human-code-review:$SHORT_SHA"
gh api --paginate "repos/$OWNER/$REPO/pulls/$N/reviews" \
  --jq ".[] | select(.user.login == \"$VIEWER\" and ((.body // \"\") | contains(\"<!-- $MARKER -->\"))) | .html_url"
```

If it returns a URL, this head already has a published human review. Print the URL and stop; do not duplicate. A new head has a different marker, so a fresh walkthrough can publish against it.

## Verdict rules

| Event | When | Notes |
|---|---|---|
| `APPROVE` | The human chooses **Approve** | GitHub rejects approving your own PR. |
| `COMMENT` | The human chooses **Comment**, or is the PR author | Never blocks the PR. |
| `REQUEST_CHANGES` | The human explicitly chooses it | Blocks until dismissed; only the human can dismiss it. |

- If `AUTHOR == VIEWER`, offer only **Comment** and explain why; do not attempt `APPROVE` or `REQUEST_CHANGES`.
- An empty or skipped verdict cancels publishing and returns to the summary. Never choose a verdict for the human.
- The skill never merges, closes, dismisses, or edits the PR after posting.

## Limits and secrets

- GitHub’s review body and comment limit is 65,536 characters. Refuse a body or comment over about 60,000 characters and ask for a shorter version; do not truncate.
- Scan the body and each comment for likely credentials (`ghp_`, `github_pat_`, `AKIA`, `xox[bap]-`, private-key headers, long mixed-case tokens) before posting. A hit stops publishing until the human redacts it.
- Do not add `@` mentions. The human’s own text may contain them; do not strip or add any.

## Failure ladder

1. **Primary POST** — inline comments + file-level comments in the body.
2. **HTTP 422 naming a comment, path, line, or “part of the diff”** — retry once with the body-only payload below. This preserves every comment in the review body and still delivers the verdict. Report “comments posted in the review body instead of inline.”
3. **Any other 4xx** — report the exact error and the access fix. Nothing was published; keep the local review in `$SCRATCH/review.md`.
4. **Network failure** — report it; do not retry in a loop.

### Body-only fallback

```bash
jq '.body = (.body
      + "\n\n### Inline comments (not anchored)\n\n"
      + ([.comments[] | "#### `\(.path):\(.line)`\n\n\(.body)"] | join("\n\n")))
    | del(.comments)' \
  "$SCRATCH/review-payload.json" > "$SCRATCH/review-payload-fallback.json"
```

Then POST `review-payload-fallback.json` with the same endpoint. The marker remains in the body, so a re-run still detects it.

If the fallback also fails, print the API error, state that nothing was published, and point at the local review. Never retry with a different event or a different account.

## Final report

Include:

- review `html_url`, `state`, and the event;
- `Reviewed x/y · Passed p · Commented c (i inline, f in the body) · Not reviewed z` (plus `· Ignored g generated` when `N_IGNORED > 0`);
- the head SHA the review was submitted against;
- whether the body-only fallback was used;
- “Nothing was merged, closed, or dismissed.”;
- the `$SCRATCH` path.

Editing or dismissing the review is the human’s action on GitHub; the skill does not automate it.
