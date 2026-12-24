# AGENTS.md

Guidelines for coding agents working in `CodandoTV/agent-skills`.

## Repository Overview

This repository contains plain `SKILL.md` agent skills (no build step, runtime, or package manager):

- `skills/` — Publicly distributed skills (`cdtv-*`), discovered by `npx skills add` and validated by `tools/validate-skills.py`.
- `.agents/skills/` — Repo-specific internal skills (e.g., `trigger-release`, marked with `metadata.internal: true` so they are not exposed in the public catalog).
- `tools/` — Skill validator, fixture tests, global deploy/sync/link helpers, and `release.sh`.

## Skill Conventions

- **Frontmatter**: `name` must be kebab-case and match the skill's directory name.
- **Catalog cap**: Keep `description` at or under **500 characters** (flattened); longer descriptions are truncated at the tail where trigger phrases live.
- **Invocation flags**: Use kebab-case (`disable-model-invocation`, `user-invocable`), never camelCase.
- **Bundled resources**: Keep `references/`, `scripts/`, and `assets/` beside the `SKILL.md` that cites them; every cited path must exist.

## Local Development & Verification

Run before committing or pushing:

```bash
python3 tools/validate-skills.py   # frontmatter, 500-char cap, cited paths
make test                          # fixture tests for scripts in tools/
```

When developing skills locally, prefer `make link` (or `make deploy` / `make sync`) over `npx skills add`.

## Releases

1. Add `## [X.Y.Z] - YYYY-MM-DD` and its entries to `CHANGELOG.md` and commit.
2. Use the repo-local `trigger-release` skill (or run `bash tools/release.sh X.Y.Z --dry-run` followed by `make release VERSION=X.Y.Z`).
