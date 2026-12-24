---
name: trigger-release
metadata:
  internal: true
description: >-
  Trigger and publish a release for the agent-skills repository using
  tools/release.sh and CHANGELOG.md. Validates preconditions, runs a dry-run,
  confirms with the user, tags and pushes, and creates the GitHub release. Use
  when the user says "trigger a release", "publish a release", "cut a release",
  or "release version X.Y.Z".
---

Publish a release for the `agent-skills` repository using `tools/release.sh`
(or `make release VERSION=x.y.z`).

If `CHANGELOG.md` already has an unreleased `## [X.Y.Z] - YYYY-MM-DD` section
committed, this skill uses it directly. Otherwise, it drafts the section from
`## [Unreleased]` and commits since the latest tag, updates `CHANGELOG.md`
(including the `[Unreleased]` and `[X.Y.Z]` reference links) after user
confirmation, and commits it. It then validates the repository, runs a dry-run,
asks for explicit human approval, executes the release, and verifies the
published GitHub release.

## Process

### 1. Resolve the target version

If the user provided a version (`1.2.0` or `v1.2.0`), strip any leading `v`
and verify it matches `major.minor.patch` (`^[0-9]+\.[0-9]+\.[0-9]+$`).

If the user did not provide a version, inspect `CHANGELOG.md` and existing tags
to find the candidate version:

```bash
grep -E '^## \[[0-9]+\.[0-9]+\.[0-9]+\]' CHANGELOG.md | head -n 5
git tag --sort=-v:refname | head -n 5
```

If the latest `## [X.Y.Z]` section in `CHANGELOG.md` does not yet have a
matching `vX.Y.Z` tag, propose `X.Y.Z` and confirm it with the user before
proceeding.

If no unreleased `## [X.Y.Z]` section exists in `CHANGELOG.md`:

1. Ensure the working tree is clean (`git status --porcelain` is empty); if
   uncommitted changes exist, stop and ask the user to commit or stash them
   first.
2. Inspect `## [Unreleased]` in `CHANGELOG.md` and the commits since the latest
   tag (`git log <latest-tag>..HEAD --oneline`). If there are no unreleased
   entries and no commits since the latest tag, stop and inform the user.
3. If the user did not provide a version, propose `X.Y.Z` based on the SemVer
   rules in `CHANGELOG.md` (Major / Minor / Patch). Draft the
   `## [X.Y.Z] - YYYY-MM-DD` entries from `## [Unreleased]` and any notable
   commits since `<latest-tag>`.
4. Present the proposed version and `CHANGELOG.md` diff to the user and ask for
   confirmation.
5. Once confirmed, update `CHANGELOG.md`:
   - Move `## [Unreleased]` entries into `## [X.Y.Z] - YYYY-MM-DD` (keeping
     `## [Unreleased]` above it).
   - Update `[Unreleased]: .../compare/v<latest-tag>...HEAD` to point at
     `vX.Y.Z...HEAD` and add `[X.Y.Z]: .../releases/tag/vX.Y.Z` at the bottom.
6. Commit `CHANGELOG.md` locally (e.g., `docs: prepare changelog for vX.Y.Z`).

**Completion criterion:** a validated `major.minor.patch` version string and a
committed `## [X.Y.Z]` section in `CHANGELOG.md`.

### 2. Run pre-flight checks

Confirm we are in the `agent-skills` repository and check git and GitHub CLI
state:

```bash
test -f tools/release.sh && test -f CHANGELOG.md
git branch --show-current
git status --porcelain
gh auth status
```

Stop with a clear reason if any of these fail:

- `tools/release.sh` or `CHANGELOG.md` is missing — wrong repository.
- `git status --porcelain` is non-empty — uncommitted changes exist; ask the user
  to commit or stash them first (do not auto-commit).
- `gh auth status` fails — tell the user to run `gh auth login`.

If the current branch is not `main` (or `HEAD` differs from `origin/main` after
fetching), warn the user and ask whether to proceed anyway or switch/pull first.

**Completion criterion:** clean working tree, authenticated `gh`, and branch
confirmed.

### 3. Dry-run and confirm (HITL)

Run the release script in dry-run mode:

```bash
bash tools/release.sh <version> --dry-run
```

This runs `python3 tools/validate-skills.py`, verifies the working tree is
clean, checks that `CHANGELOG.md` has a non-empty `## [<version>]` section,
checks that `v<version>` does not already exist, warns if the `[Unreleased]`
compare link does not point at `v<version>...HEAD`, and prints the target
commit and release notes.

If `--dry-run` exits non-zero, stop and report the exact error to the user.

Otherwise, present the dry-run summary to the user:

- Target tag: `v<version>` on commit `<short-sha>` (`<branch>`)
- Release notes extracted from `CHANGELOG.md`
- Any warnings (such as a stale `[Unreleased]` compare link)

Ask for explicit confirmation before executing the live release (which creates an
annotated tag, pushes `HEAD` and `v<version>` to `origin`, and creates a GitHub
Release). Silence or ambiguity is not consent — wait for a clear yes.

**Completion criterion:** dry-run passed and the user explicitly approved
publishing `v<version>`.

### 4. Publish the release

Run the release via `make` (or `tools/release.sh` directly):

```bash
make release VERSION=<version>
```

If it fails partway through (for example, tag pushed but `gh release create`
failed), report the exact error and current git/tag state without retrying
blindly.

**Completion criterion:** `make release VERSION=<version>` exits 0.

### 5. Verify and report

Confirm the GitHub release is live and print its URL:

```bash
gh release view "v<version>" --json url,tagName,publishedAt
```

Report the published release URL to the user.

## Edge cases

- **Dirty working tree** — `tools/release.sh` refuses to run; list the dirty
  files and stop.
- **Missing or empty `CHANGELOG.md` section** — If no unreleased `## [X.Y.Z]`
  section exists, Step 1 drafts it from `## [Unreleased]` and commits since the
  latest tag, confirms with the user, and commits `CHANGELOG.md`. If
  `## [X.Y.Z]` exists but is empty, `tools/release.sh` refuses to run; ask the
  user what entries to add.
- **Tag already exists** — `tools/release.sh` refuses to overwrite an existing
  tag; stop and report it.
- **Skill validation fails** — `tools/validate-skills.py` failed; report the
  failing skill and error and stop.
- **Stale `[Unreleased]` compare link** — `tools/release.sh` prints a warning
  but does not fail; surface the warning during step 3 so the user can decide
  whether to fix it before tagging.
