---
name: cdtv-open-pr
description: Open a pull request for the current branch with a fixed-shape description — one sentence for the problem target with a Closes line per issue, one for how it is solved, then a Mermaid diagram chosen by the change — a sequence diagram when changed components communicate, high-level data flow for a bug fix, or an app-to-dependency diagram for a dependency update. Use once the work is committed and pushed, when the user says "open a PR", "raise/create a pull request", or "put this up for review".
---

Open the pull request for the current branch.

Every PR this skill creates carries the same **fixed shape**: one sentence naming the problem it targets and a `Closes <issueLink>` line for each issue it resolves, one sentence for how it is solved, then one Mermaid diagram chosen by the kind of change — a sequence diagram when the changed components communicate, a high-level data-flow diagram for a bug fix, or an app-to-dependency diagram for a dependency update.

- **Problem target** — one sentence, the thing that was wrong or missing, then one `Closes <issueLink>` line per issue the change resolves (none when the branch closes no issue).
- **How it is solved** — one sentence, the mechanism that fixes it.
- **Blast radius** — one `mermaid` diagram chosen in step 5: a sequence diagram for a software change whose Dart, Kotlin, or Python components communicate, a high-level data-flow diagram for a bug fix, or an app-to-dependency diagram for a dependency update.

Short is the point. One sentence per section; the `Closes` line is a reference, not prose, and the diagram carries the structure that prose would spend a paragraph on. When the change has no dependency version update and no cross-component flow to map, say so in one line instead of drawing a diagram.

`cdtv-triage-work` owns branch + commit. This skill starts once commits exist and owns only the PR.

## Process

### 1. Confirm there is something to open

```bash
git branch --show-current
git symbolic-ref --short refs/remotes/origin/HEAD    # → e.g. origin/master
git log origin/<base>..HEAD --oneline
```

Resolve `<base>` from `origin/HEAD`; if that fails, use whichever of `master` and `main` exists, and ask the user which one is the base when both do.

Stop with a one-line reason when any of these is true:

- The current branch **is** the base branch — nothing to open.
- `git log origin/<base>..HEAD --oneline` is empty — no commits ahead of base.

**Completion criterion:** a named head branch, a named base branch, and a non-empty commit list.

### 2. Make sure the head branch is on the remote

```bash
git rev-parse HEAD
git rev-parse origin/<head>          # may fail if never pushed
```

Push when the branch is missing upstream or the local commit differs:

```bash
git push -u origin <head>
```

**Completion criterion:** `origin/<head>` points at the same commit as `HEAD`.

### 3. Refuse to duplicate a PR

```bash
gh pr list --head <head> --json number,url,state --jq '.[] | select(.state=="OPEN")'
```

If an open PR already exists, stop and print its URL — do not create a second one. Offer to update its body instead.

**Completion criterion:** no open PR exists for `<head>`, or the run stopped.

### 4. Resolve the issues this closes

The `Closes` line is only as good as the link. Resolve it before writing the body, cheapest source first:

1. **The user's request** — if they named an issue (`#42`, an `.../issues/42` URL, or "closes 42"), that is authoritative. Use exactly the issues named there.
2. **The branch commits**:
   ```bash
   git log origin/<base>..HEAD --format='%s%n%b'
   ```
   Scan subjects and bodies for a GitHub closing keyword (`close`, `closes`, `closed`, `fix`, `fixes`, `fixed`, `resolve`, `resolves`, `resolved`) followed by `#N` or `owner/repo#N`. Plain mentions, `Refs`, and vague prose are not closing references.
3. **The branch name** — accept only an explicit `#N` or `owner/repo#N`. A bare number in a branch name is not an issue number.
4. **Ask once** — when none of the above names an issue, ask: "Which issue(s) does this PR close? Paste `#N`, `owner/repo#N`, or the issue link(s), or say none." Do not search issues by title and do not guess.

Verify each reference and read the issue so the problem sentence can use its vocabulary:

```bash
gh issue view <N> --json number,title,state,url,labels
gh issue view <N> --repo <owner>/<repo> --json number,title,state,url,labels   # another repository
```

Normalize to the exact body form: `#N` for an issue in the PR's repository, `owner/repo#N` for another one. Full issue URLs are not the documented closing syntax. Deduplicate and keep the order found; an already-closed issue stays in the list.

When `gh issue view` fails, the reference is wrong or inaccessible: ask the user. Do not substitute a nearby issue and do not invent one. If the user says there is none, keep the list empty — the body then omits the line.

**Completion criterion:** a deduplicated, verified list of issue references in their final body form, or an empty list after the user confirms there is no issue.

### 5. Read the change and pick the diagram

This is the only step that needs judgement, so do it before writing a word. One diagram per PR: classify the change first, then read the evidence the chosen diagram needs.

```bash
git log origin/<base>..HEAD --format='%h %s'
git diff origin/<base>...HEAD --name-only
git diff origin/<base>...HEAD --name-only -- '*.dart' '*.kt' '*.py'
```

Classify with the commits first, the linked issue's labels second, and the issue text last:

- **Dependency update** — dependency or build-tool versions changed and the bump is the substantive change. Signals: commit subjects `chore(deps)`, `build(deps)`, or `fix(deps)`; a head branch starting with `renovate/` or `dependabot/`; a linked issue that asks for the dependency update. Code edits that only adapt call sites keep this mode. A bump that rides along with a real feature or fix does not.
- **Bug fix** — every behavior commit is `fix:` or `fix(scope):` (no `feat`, `refactor`, `perf`, or `revert` commit), or the linked issue carries a `bug` label. When commits and labels are inconclusive, use the issue title and text; if it is still unclear, treat the branch as a software change.
- **Software change** — every other branch that touches a `.dart`, `.kt`, or `.py` file.
- **No diagram** — no software component remains after the exclusions below and no dependency version changed, or a software change has no cross-component data flow to draw (a self-contained fix). Write one line instead: "No cross-component data flow to map for this change."

Pick the template:

- Dependency update → 7c.
- Bug fix → 7b at layer level.
- Software change → 7a when at least two changed components call each other or hand each other data; otherwise 7b at component level.
- No diagram → the one-line note in step 6.

A bug fix that happens to touch communicating components still uses 7b: the kind of change wins over the shape of the code.

Only `.dart`, `.kt`, and `.py` files are software components for 7a and 7b. Leave out everything else: Markdown, YAML/JSON, Gradle and other build/config files (including `.kts`), generated code (`*.g.dart`, `*.freezed.dart`, `build/`, `*_pb2.py`), and tests (`test/`, `tests/`, `*_test.dart`, `*Test.kt`, `test_*.py`). Dependency declarations and lockfiles are not software components, but they are the evidence for 7c:

```bash
git diff origin/<base>...HEAD -- '*pubspec*' '*build.gradle*' '*settings.gradle*' '*libs.versions.toml' '*gradle.properties' '*gradle-wrapper.properties' 'requirements*.txt' 'pyproject.toml' 'poetry.lock' 'uv.lock'
```

Read the manifest or lockfile hunk for the old and new version strings and for the name of the project or module that declares them (`pubspec.yaml` `name:`, the Gradle root or module name, `pyproject.toml` `[project] name`, else the repository name).

For each remaining component, name the component and the data it handles — models, DTOs, state objects, function parameters and return types, JSON payloads. Read the changed files and follow each data contract to the component that produces it and the component that consumes it; search the repository for the type or function name (`rg` or `git grep`, filtered to the three extensions) when the diff alone doesn't show the flow. For 7a, use the same search to prove the caller→callee relationship and the order of the messages; if the order cannot be established, use 7b.

An adjacent unchanged component is allowed only as the producer or consumer an edge needs to land on; do not rebuild the whole architecture.

**Completion criterion:** one mode chosen with its evidence; every changed `.dart`/`.kt`/`.py` file is a participant, a node, an edge or message label, a layer it collapses into, or a stated exclusion; in dependency mode, every direct version bump is identified with its old and new value.

### 6. Write the body

Write it to a temp file, never inline in the shell — backticks in a Mermaid block will execute.

````markdown
## Problem target

<one sentence>

Closes <issueLink>

## How it is solved

<one sentence>

## Blast radius

```mermaid
<the 7a, 7b, or 7c diagram>
```
````

The block under `## Blast radius` is the diagram selected in step 5, not a dependency graph unless 7c was selected. When step 5 selected no diagram, replace it with the one-line note from step 5.

`<issueLink>` is the reference resolved in step 4 — `#42`, or `owner/repo#42` for another repository. Write one `Closes` line per issue, each with its own keyword, and omit the line entirely when the list is empty. It is a reference, not a sentence: the two-sentence rule below counts only the prose. Put the line(s) directly under the problem sentence with a blank line around them, so the issue reads as the problem being targeted.

Rules for the two sentences:

- Exactly one sentence each, ending in a period, under ~25 words.
- **Problem target** names the problem, not the code: what was broken, missing, or risky before this branch.
- **How it is solved** names the mechanism: what now happens instead, in the same vocabulary as the repository.
- For a bug fix, name the symptom the change removes; for a dependency update, name the outdated dependency and the constraint it broke; for a feature, name the missing capability.
- Read them back-to-back — if the second one only restates the first in the past tense, rewrite it.

### 7. Draw the diagram

Use the template selected in step 5. Every template is one `mermaid` block; keep the default theme, and keep the block short enough to read at a glance.

#### 7a. Sequence diagram — changed components that communicate

Use this when at least two changed components call each other or hand each other data. The sequence shows the messages in the order the change runs.

- Start with `sequenceDiagram` and declare every participant: `participant vm as CheckoutViewModel`. Use 2–6 participants, at least two of them changed. One adjacent unchanged component is allowed as an endpoint.
- Write requests and commands with `->>` and returns or emitted data with `-->>`. Label each message with the data or the operation and its payload: `onPay(cart)`, `submit(Order)`, `OrderResult`, `CheckoutState`. Keep it to 3–10 messages.
- Use `alt`, `opt`, or `loop` only for a branch or loop that exists in the diff. Do not add notes, activation bars, or styling.
- If the order of the messages cannot be established from the diff, use 7b instead of inventing a sequence.

```mermaid
sequenceDiagram
    participant screen as CheckoutScreen
    participant vm as CheckoutViewModel
    participant repo as OrderRepository
    screen->>vm: onPay(cart)
    vm->>repo: submit(Order)
    repo-->>vm: OrderResult
    vm-->>screen: CheckoutState
```

#### 7b. Data-flow diagram — bug fixes and software changes without communication

Use this for a bug fix (layer level) and for a software change whose components do not communicate (component level).

- Start with `flowchart LR`, so producer → consumer reads left to right; use `flowchart TD` only when the flow branches.
- A bug fix shows 2–7 nodes at layer or system level — screen, view model, repository, API, local store — collapsing files into the layer they belong to. Append ` - fixed` to the node where the bug landed. Show only the path the data travels, plus one adjacent unchanged layer where an edge needs an endpoint.
- A software change without communication shows 2–15 component-level nodes, one per component, with the changed component plus the components it touches.
- Every edge runs from the component that produces the data to the component that consumes it, and is labelled with the data itself: `-->|SiteContent|`, `-->|OrderRequest|`, `-->|CheckoutState|`. Do not label edges with reads, calls, or renders.

```mermaid
flowchart LR
    screen["Checkout screen"] -->|cart| vm["CheckoutViewModel - fixed"]
    vm -->|OrderRequest| repo["OrderRepository"]
    repo -->|OrderResult| vm
    vm -->|CheckoutState| screen
```

#### 7c. Dependency diagram — dependency updates

Use this when the branch bumps dependency versions.

- Start with `flowchart LR`. One node for the app, main system, or module that declares the dependency; one node per direct dependency whose version changed. When a version catalog declares it, use the main app or module that consumes it.
- Every edge runs from the declaring system to the updated dependency and carries the version change: `-->|3.5.6 to 4.1.0|`. Use `added 4.1.0` or `removed 3.5.6` when the dependency was not simply bumped. Do not draw dependency-to-dependency edges and ignore transitive lockfile churn.
- The dependency node label is the dependency name without a version, so the edge carries the change: `koin["Koin"]`. Keep the diagram under about 10 nodes. When more than 8 direct dependencies changed, show the major and minor bumps individually and group patch-only bumps into one node labelled `patch updates`, with its edge labelled `patch bumps`.
- If a version cannot be read from the manifest or lockfile, label the edge `version updated`; never guess a number.

```mermaid
flowchart LR
    app["MyApp"] -->|3.5.6 to 4.1.0| koin["Koin"]
    app -->|2.0.21 to 2.1.0| kotlin["Kotlin"]
```

#### Rules for every diagram

- One `mermaid` block only. Wrap every flowchart node label in double quotes; edge labels are already delimited by the pipes. Keep `(`, `)`, `[`, `]`, `{`, `}`, `<`, `>`, `|` and backticks out of flowchart node and edge labels — unquoted or markup punctuation is the usual cause of a broken diagram. Write generics plainly (`User list`, not `List<User>`). Sequence message text is free text, but keep `;` and backticks out of it.
- One node or participant per component that produces, transforms, or consumes data: screens, view models, services, repositories, data sources. Keep ids short and lowercase and labels in human language. Data classes, DTOs, and state types are data, not nodes: put them on edges or messages, and add a node only when the file itself does work.
- Never use `end` as a flowchart node id. Avoid `classDef` and styling: the default theme already reads correctly on GitHub.
- Group with `subgraph` only when data genuinely crosses layers or languages (Dart UI → Kotlin shared → Python API), and give each subgraph a quoted title.
- Every node or participant has at least one edge or message; every edge or message carries a concrete data, operation, version, or bump label.
- Every changed `.dart`/`.kt`/`.py` file is a participant, a node, a message or edge label, collapsed into the layer it belongs to, or a stated exclusion (generated, test, wiring-only). In dependency mode, code files that only adapt to the new dependency are covered by the app node.
- Leave out generated files, tests, build/config, and wiring-only code that carries no data.

**Completion criterion:** the block matches the mode selected in step 5, every edge or message carries data, an operation, a version, or a bump, every node or participant has an edge or message, and the block is valid Mermaid for its type.

### 8. Create the PR

Derive the title from the commits in conventional-commit form (`feat(ui): add dark mode toggle`), under 72 characters.

```bash
gh pr create \
  --base <base> \
  --head <head> \
  --title "<title>" \
  --body-file /tmp/cdtv-open-pr-body.md
```

If `gh` is missing or `gh auth status` fails, stop and say what to install or run.

**Completion criterion:** `gh pr create` exits 0 and prints a PR URL.

### 9. Verify and report

```bash
gh pr view --json url,body,baseRefName,closingIssuesReferences
gh repo view --json defaultBranchRef --jq .defaultBranchRef.name
```

Confirm the body has both sentence sections, one `Closes` line per issue resolved in step 4 (or none), and one fenced `mermaid` block matching the mode selected in step 5 — sequence participants and messages, layer nodes with ` - fixed`, or app-to-dependency edges with version or bump labels — or the one-line note when step 5 selected no diagram.

GitHub links closing keywords only when the PR targets the repository's default branch. When `baseRefName` differs from that branch, say plainly that the `Closes` lines are inert until the merge reaches the default branch.

When the base **is** the default branch and an issue was expected, confirm `closingIssuesReferences` lists each one. If it does not, rewrite the body once with `gh pr edit --body-file` and re-check; if it still does not, print the URL with an explicit warning that GitHub did not link the issue. Then print:

```
🚀 PR opened: <URL>
```

The skill is done when the URL is printed. Do not merge, do not request reviewers, and do not edit the PR after creation for any other reason unless the user asks.

## Edge cases

- **Empty diff after commits** — the branch is ahead but the merge-base diff is empty; report it and stop rather than opening an empty PR.
- **Detached HEAD** — ask which branch to open the PR from.
- **Base branch not fetched** — `git fetch origin <base>` before diffing.
- **No components and no dependency bump** — no software component remains after the exclusions and no dependency version changed; omit the Mermaid block and write the note from step 5. Keep the two sentences.
- **Only tests, generated code, or wiring** — the same note, unless a dependency version changed; a dependency bump still gets 7c.
- **Dependency bump plus a real behavior change** — not 7c; use the bug-fix or software diagram and keep the bump out of it.
- **Bump that forces call-site migration** — still 7c; the app node covers the adapted code.
- **Transitive-only lockfile bump** — no direct dependency changed; show the direct dependency that pulled it in with a `transitive update` edge, or use the one-line note, never a guessed direct bump.
- **Changed components do not communicate** — 7b, never a sequence.
- **Message order not derivable** — 7b; do not invent a sequence.
- **Only one changed component** — 7b; a sequence needs at least two changed participants. If no other component produces or consumes its data, use the one-line note.
- **Unreadable dependency version** — label the edge `version updated`; never guess.
- **Many dependency bumps** — show major and minor bumps individually, group patch-only bumps, and keep the diagram under about 10 nodes.
- **Local bug fix with no cross-component flow** — one-line note instead of inventing an edge.
- **No issue to close** — step 4 asked and the answer was none; omit the `Closes` line instead of inventing one.
- **Unresolvable issue reference** — `gh issue view` fails; ask the user, do not substitute a nearby issue.
- **Base is not the default branch** — GitHub ignores closing keywords; keep the line only as a reference and say it will not auto-close.
- **Several issues** — one `Closes` line each, every line carrying its own keyword; no bare `#10, #11` continuation.
- **Issue already closed** — keep the line; linking a closed issue is harmless.
- **Data flow leaves the diff** — include the nearest unchanged producer or consumer as one adjacent node only.
- **New type with no producer or consumer** — no edge exists; note it instead of inventing a node or self-edge.
- **Diagram won't render** — check for quoted-label mistakes, angle-bracket generics, a stray `end` id, or an unclosed `subgraph`; for a sequence, check the `participant` aliases, the `->>` and `-->>` arrows, and that every `alt`, `opt`, or `loop` is closed; for a dependency diagram, check the app → dependency direction and the version labels. Fix and re-verify with step 9.
