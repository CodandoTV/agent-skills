# Changelog

All notable changes to the skills in this repository are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this
repository uses [Semantic Versioning](https://semver.org/spec/v2.0.0/). A release is
an annotated git tag `vX.Y.Z` on `main`: there is no build artifact, so the tag *is*
the version.

What the version numbers mean for a skill, which is not quite library software:

- **Major** — renaming or removing a skill; changing which requests the skill claims
  (the trigger phrases and conditions in `description`); changing an output contract
  something downstream depends on (the fixed PR shape of `cdtv-open-pr`, the verdict
  banner and inline comments of `cdtv-code-review`); renaming or removing a file the
  body cites.
- **Minor** — a new checklist, reference, or capability; a new optional input.
- **Patch** — wording, typos, prose tightened without moving triggers or outputs.

## [Unreleased]

## [4.2.0] - 2026-12-24

### Added

- `cdtv-setup-glossary` skill to scan a repository, resolve naming and structure
  ambiguities with the user, and generate or update `CONTEXT.md` /
  `CONTEXT-MAP.md` and assistant placement directives.
- Repo-internal `trigger-release` skill, `AGENTS.md`, and `CLAUDE.md` for
  releasing and maintaining skills in this repository.

## [4.1.0] - 2026-12-16

### Changed

- `cdtv-human-code-review` now filters out generated files in Phase 0 and lists
  them in Phase 1 instead of prompting on them: `.gitattributes`
  `linguist-generated` rules (fetched read-only from the PR head, with
  `-linguist-generated` / `linguist-generated=false` overrides respected and
  `.gitattributes` itself never ignored), built-in codegen/build/minified path
  patterns (keeping lockfiles reviewable unless marked in `.gitattributes`), and
  top-of-file `@generated` or `generated ... do not edit/modify` comment
  headers. When every changed file in a PR is generated, the walkthrough reports
  them in Phase 1 and stops cleanly.
- `cdtv-human-code-review` now prints the entire diff section of every
  reviewable file verbatim from first line to last line, removing the 300-line
  paging cutoff and explicitly forbidding summarizing, eliding, or truncating a
  reviewable file.

## [4.0.0] - 2026-12-06

### Changed

- `cdtv-open-pr` now picks the PR diagram from the kind of change: a sequence
  diagram when two or more changed Dart, Kotlin, or Python components exchange
  calls or data, a high-level data-flow diagram for a bug fix with the fixed
  component marked, and an app-to-dependency diagram with the old and new
  versions for a dependency update. The diagram still sits under `## Blast
  radius`, but the fixed PR shape changes, so this is a major release.

## [3.0.0] - 2026-12-06

### Changed

- Renamed every skill with the `cdtv-` prefix: `local-triage-work` →
  `cdtv-triage-work`, `local-open-pr` → `cdtv-open-pr`, `local-code-review` →
  `cdtv-code-review`, `local-address-pr-comments` → `cdtv-address-pr-comments`,
  and `human-code-review` → `cdtv-human-code-review`. This is a breaking rename:
  install and invoke the new names. The hidden GitHub markers keep their
  pre-rename names so comments posted by earlier versions are still recognized.
  Release sections below keep the names each release shipped under.

### Fixed

- `cdtv-human-code-review` now prints every changed file before its Pass/Comment
  prompt: the file index is no longer capped at 60 rows, and binary, lockfile,
  minified, and vendored sections are shown instead of collapsed. A display
  audit blocks the summary until every file has been shown, unless the human
  stopped the walkthrough early.

## [2.3.0] - 2026-12-05

### Added

- `human-code-review` — walk a GitHub pull request one file at a time: show each
  file's diff, record the human's **Pass** or **Comment** decision, then
  optionally publish the collected comments and a human-chosen verdict as a
  GitHub review. No clone is required and PR code is never executed.
- `skills/human-code-review/scripts/split-patch.sh` — split a `gh pr diff` patch
  into per-file sections plus a tab-separated path/anchor map.
- `skills/human-code-review/scripts/review-payload.jq` — build the create-review
  payload, putting line comments inline and file-level comments in the body.
- `tools/test-split-patch.sh` and `tools/test-review-payload.sh` — fixture tests
  for both scripts, run by `make test` and CI.

### Changed

- README documents the fifth skill, its install and update commands, its
  requirements, and the new layout entries.
- `make test` and the validate workflow run the two new fixture tests.

## [2.2.0] - 2026-11-17

### Added

- `local-address-pr-comments` — work through a GitHub pull request's review threads
  and conversation comments from a clone on its head branch, one prompt per item:
  **Fix and resolve** applies the smallest change, runs the narrowest check, makes one
  local commit, and resolves the thread; **Comment and resolve** posts an approved
  reply and resolves the thread; **Skip** leaves both alone. Never pushes, so resolved
  threads point at commits only the local clone has until the user pushes.
- `skills/local-address-pr-comments/scripts/fetch-comments.sh` — builds the triage
  queue from the GraphQL review threads plus the REST reviews and conversation
  comments, normalized with the ids a reply or a resolve needs.
- `skills/local-address-pr-comments/scripts/queue.jq` and
  `tools/test-fetch-comments.sh` — the queue builder's jq program, out of the shell
  heredoc so `make test` and CI run it over fixtures without a network or a live pull
  request, plus the fixtures themselves.
- `skills/local-address-pr-comments/references/response-strategies.md` — how to decide
  between fixing and answering each kind of review comment.

### Changed

- README documents the fourth skill, its install and update commands, its
  requirements, and the layout entry.

## [2.1.0] - 2026-11-14

### Added

- `local-triage-work` — turn a GitHub issue link or a text description of a bug,
  feature, or tech debt into an agreed plan and local commits: interview the user,
  design a strategy, present the implementation plan for review, then on approval cut
  a feature branch from the updated base branch and commit each step. Never pushes or
  opens a PR.

### Changed

- `local-open-pr` now names `local-triage-work` as the owner of branch and commits,
  replacing the reference to `local-feature-branch-pr`, which does not ship in this
  repository.
- README documents the three-skill pipeline and includes `local-triage-work` in the
  install, update, and layout instructions.
- Base-branch resolution is now unambiguous in `local-open-pr` and
  `local-triage-work`: use the only `master`/`main` that exists, and ask when both do,
  instead of preferring one and asking at the same time.

## [2.0.0] - 2026-11-14

### Added

- `make link`, `make sync`, `make deploy`, and `make drift` (scripts under `tools/`)
  so the installed copy in `~/.agents/skills` and this checkout cannot diverge
  unnoticed, plus `make release`, which validates, tags, pushes, and publishes notes
  from this file.
- README section "Editing a skill" documenting which side is writable and what to run
  after a change.

### Changed

- `local-open-pr` now links the issue(s) a PR resolves: the body carries one
  `Closes #N` (or `Closes owner/repo#N`) line per issue, resolved from the user's
  request, the branch commits, or the branch name, verified with `gh issue view`,
  and omitted when the branch closes none. This changes the fixed PR shape, so it
  is a major release.

## [1.0.0] - 2026-11-14

### Added

- `local-code-review` — review a GitHub pull request from a clone checked out on the
  PR's updated base branch: PR summary, diff-health checklist, integration with local
  code, tests and regressions, a green/yellow/orange/red diagnostic, and per-finding
  triage that publishes the accepted findings to GitHub.
- `local-open-pr` — open the pull request for the current branch with a fixed shape:
  one sentence for the problem target, one for how it is solved, and a Mermaid
  data-flow diagram of the Dart, Kotlin, and Python components the diff touches.
- `tools/validate-skills.py` plus the `validate-skills` workflow, keeping frontmatter,
  the catalog description cap, and the paths cited by each body in sync.

[Unreleased]: https://github.com/CodandoTV/agent-skills/compare/v4.2.0...HEAD
[4.2.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v4.2.0
[4.1.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v4.1.0
[4.0.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v4.0.0
[3.0.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v3.0.0
[2.3.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v2.3.0
[2.2.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v2.2.0
[2.1.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v2.1.0
[2.0.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v2.0.0
[1.0.0]: https://github.com/CodandoTV/agent-skills/releases/tag/v1.0.0
