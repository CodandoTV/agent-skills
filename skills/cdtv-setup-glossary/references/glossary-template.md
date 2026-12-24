# Glossary & Placement Template

Adapt the sections below to match the repository's actual stack, directory
structure, and agreed domain language. Remove rows that do not apply.

---

## Single-Context `CONTEXT.md` Template

```markdown
# Domain Glossary

Canonical domain terms for this repository. Use these exact terms in code,
file names, symbols, and documentation.

| Term | Definition | Avoid (Do Not Use) | Owning Path |
| :--- | :--- | :--- | :--- |
| **<Term>** | <1-2 sentence definition> | <Deprecated synonyms> | `<path/>` |

# Component Placement & Naming

When creating a new file or component, match its responsibility to a row below:

| Responsibility | Folder Pattern | Naming Convention | Example |
| :--- | :--- | :--- | :--- |
| **<Role>** | `<folder/pattern/>` | `<FileNamePattern>` | `<real/example/Path.ext>` |

# Disambiguation & Deprecated Patterns

- **<Edge case 1>:** <Clear rule deciding between two similar folders/names.>
- **Deprecated — do not imitate:** <Legacy folders or suffixes to avoid in new code.>
```

---

## Multi-Context `CONTEXT-MAP.md` Template

Use when the repository has distinct bounded contexts or feature modules:

```markdown
# Context Map

Each module owns its own `CONTEXT.md` glossary and placement rules.

| Context / Module | Responsibility | Glossary |
| :--- | :--- | :--- |
| **<Module>** | <What this context owns> | [<module>/CONTEXT.md](<path/to/CONTEXT.md>) |
```

---

## Assistant Directive Snippet (`AGENTS.md` / `GEMINI.md` / `CLAUDE.md` / `.agents/rules/naming-and-placement.md`)

```markdown
## Naming & Component Placement

Before creating a new file, folder, or component:
1. Read `CONTEXT.md` (and `CONTEXT-MAP.md` if present).
2. Use only canonical domain terms—never use terms listed under **Avoid**.
3. Place the file in the folder matching its responsibility in the placement table.
4. If a concept is missing or ambiguous, ask before creating the file.
```
