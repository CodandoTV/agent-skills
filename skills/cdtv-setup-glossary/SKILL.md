---
name: cdtv-setup-glossary
description: >-
  Generate or update a project domain glossary (CONTEXT.md or CONTEXT-MAP.md)
  and component folder-placement rules so code assistants choose consistent
  names and directories. Use when setting up naming conventions, onboarding an
  AI assistant to a repository, or on "create a glossary", "define naming
  rules", "where should new components go", "standardize folder structure".
---

# Project Glossary & Folder Placement Rules

Scan the repository, resolve ambiguities with the user, and produce a concise
glossary + folder-placement guide (`CONTEXT.md`, or `CONTEXT-MAP.md` with
per-module `CONTEXT.md` files) wired into `AGENTS.md` / `GEMINI.md` / `CLAUDE.md` so code
assistants consult it before creating any new file, folder, or symbol.

The skill directory is the base directory printed in `<skill_resources>`; call
it `$SKILL_DIR`. Resolve every reference path against it.

## Rules

- **Ground everything in the actual repository.** Never invent folders,
  modules, or conventions you did not observe in the codebase or agree on with
  the user.
- **Keep `CONTEXT.md` free of implementation tutorials.** It is a naming and
  placement reference, not a spec or changelog.
- **Do not overwrite existing rules without showing the diff/plan first.** If
  `CONTEXT.md`, `CONTEXT-MAP.md`, `AGENTS.md`, `GEMINI.md`, or `CLAUDE.md`
  already exist, merge new entries cleanly and preserve unrelated instructions.

---

## Phase 1 — Scan the codebase

1. Inspect the repository root and main source directories (`src/`, `app/`,
   `packages/`, `modules/`, etc.).
2. Identify:
   - **Architecture / module layout:** single-context repo vs. multi-module /
     multi-context repo.
   - **Component roles and folder patterns:** where API handlers, use cases,
     domain models, repositories, UI components, utilities, and tests live.
   - **Naming conventions:** file suffixes (`*Controller`, `*UseCase`,
     `*Repository`, `*ViewModel`, `*.test.ts`), casing (`PascalCase`,
     `kebab-case`, `snake_case`), and barrel/index conventions.
   - **Terminology conflicts & legacy patterns:** overloaded terms (e.g.,
     `User` vs. `Account` vs. `Customer`) and legacy folders (e.g., `utils/`,
     `*Manager`) that should not be repeated.

---

## Phase 2 — Clarify ambiguities with the user

Present a brief summary of what you found and ask only the questions needed to
resolve ambiguity:

1. **Overloaded terms:** Which canonical term should win, and which synonyms
   should be marked **Avoid (Do Not Use)**?
2. **Scope:** Should this be a single root `CONTEXT.md`, or a `CONTEXT-MAP.md`
   pointing to per-module `CONTEXT.md` files?
3. **Legacy / deprecated patterns:** Are there existing folders or suffixes
   that assistants must **not** imitate for new code?
4. **Rule target:** Should the assistant directive be added to `AGENTS.md`,
   `GEMINI.md`, `CLAUDE.md`, or `.agents/rules/naming-and-placement.md`?

---

## Phase 3 — Generate the glossary and rules

Read `$SKILL_DIR/references/glossary-template.md` and adapt it to the
repository's stack and agreed conventions.

1. **Write `CONTEXT.md`** (and `CONTEXT-MAP.md` if multi-context):
   - **Domain Glossary table:** `Term | Definition | Avoid (Do Not Use) | Owning Path`
   - **Component Placement & Naming table:** `Responsibility | Folder Pattern | Naming Convention | Example`
   - **Disambiguation & Deprecated Patterns:** short, actionable bullet rules
     resolving edge cases (e.g., shared UI vs. feature UI, `UseCase` vs.
     `Service`).
2. **Wire the assistant directive** into `AGENTS.md`, `GEMINI.md`, `CLAUDE.md`,
   or `.agents/rules/naming-and-placement.md`:
   - Instruct the assistant to read `CONTEXT.md` (and `CONTEXT-MAP.md` if
     present) before creating any new file, folder, or component.
   - Instruct it to use only canonical domain terms, follow the placement
     table, and ask the user if a concept is missing or ambiguous.
3. **Verify:**
   - Confirm every path and example in the generated files matches real paths
     in the repository (or clearly mark planned paths).
   - Summarize the created/updated files and ask the user to review the terms.
