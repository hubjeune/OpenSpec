---
name: openspec-verify-scope
description: Verify git diff changes stay within the scope of OpenSpec change artifacts. Use when the user wants to check for out-of-scope edits, accidental changes, or scope creep in uncommitted work or branch commits. Also use when the user says "openspec verify-scope" or "opsx verify-scope".
allowed-tools: Bash(openspec:*)
license: MIT
compatibility: Requires openspec CLI and git.
metadata:
  author: openspec
  version: "1.0"
---

Verify that git diff changes stay within the scope of an OpenSpec change's artifacts (proposal, specs, design, tasks). This skill checks the reverse direction of `openspec-verify-change`: instead of asking whether every spec item is implemented, it asks whether every changed file and hunk is justified by the change.

This workflow is **strictly read-only**. Never edit, create, or delete files. Never stage, commit, revert, reset, checkout, restore, stash, clean, rebase, or merge. Do not implement tasks, update specs, or archive the change.

**Store selection:** If the user names a store (a store is a standalone OpenSpec repo registered on this machine) or the work lives in one, run `openspec store list --json` to discover registered store ids, then pass `--store <id>` on the commands that read or write specs and changes (`new change`, `status`, `instructions`, `lifecycle actions`, `list`, `show`, `validate`, `archive`, `doctor`, `context`, `schemas`, `view`). Once selected, treat `--store <id>` as sticky for the rest of the workflow. Every unscoped example of those commands below is shorthand: before running it, append the flag. For example, run `openspec status --change "<name>" --json --store "<id>"`, not the unscoped form shown below. Other commands do not take the flag. Hints printed by commands already carry the flag; keep it on follow-ups. Without a store, commands act on the nearest local `openspec/` root.

**Project check:** These steps expect a project that already uses OpenSpec. Before the first step that writes anything (`new change`, `archive`, `sync specs`, or authoring an artifact file), confirm the project has a root: run `openspec list --json` (with `--store <id>` when a store is selected). Read the JSON even if the command exits non-zero.

If an OpenSpec JSON error has `recovery: agent`, follow its `fix`, tell the user what you did, and retry the failed command. If recovery fails or requires permissions you don't have, stop and report the error. If `recovery: user`, stop and show the user the error and its fix.

If `root` is an object, continue. If `"root": null`, check the status before assuming the project is uninitialized. Commands such as `openspec new change` can create a root as a side effect.

If `"root": null` and a `status` error message starts with `Declared in` or `Invalid store declaration in` and names this project's `openspec/config.yaml` (or `config.yml`), the project uses OpenSpec but its declared store cannot be resolved. Stop before writing and show the user that error's `message` and `fix`. Do not follow the branches below.

Otherwise, with no root, what happens next depends on how this workflow was reached:

- **Auto-selected**: you chose this workflow yourself, without the user naming OpenSpec, naming this skill, or invoking this skill by name. Stop using OpenSpec and answer the request normally, as you would with no OpenSpec installed. Do not ask them to set anything up and do not mention OpenSpec setup.
- **Explicit OpenSpec request**: the user named OpenSpec, named this skill, or invoked this skill by name. Stop before writing and ask how to proceed: set this project up (`openspec init`), target a store they already have (`--store <id>`), or continue without OpenSpec for this request. Wait for their answer.

In both branches, never create the root as a side effect: do not run `openspec init` until the user asks for it, do not hand-create `openspec/` files, and do not let a command create it.

**Input**: Optionally specify a change name (and optionally a base branch/ref to diff against). If the change name is omitted, check if it can be inferred from conversation context. If vague or ambiguous you MUST prompt for available changes.

**Steps**

1. **Select the change**

   If a name is provided, use it. Otherwise:
   - Infer from conversation context if the user mentioned a change
   - Auto-select if only one active change exists
   - If ambiguous, run `openspec list --json` to get available changes and ask the user to select one

   When prompting, show all active changes returned by the list, including changes with `status: "no-tasks"`.
   Include the schema used for each change if available.
   Mark changes with incomplete tasks as "(In Progress)".

   Always announce: "Using change: <name>" and how to override (e.g., `openspec-verify-scope <other>`).

2. **Check status to understand the schema and paths**
   ```bash
   openspec status --change "<name>" --json
   ```
   Parse the JSON to understand:
   - `schemaName`: The workflow being used (e.g., "spec-driven")
   - `planningHome`, `changeRoot`, `artifactPaths`, and `actionContext`: path and scope context
   - Which artifacts exist and which are intentionally skipped (e.g., `skip_specs: true`)

3. **Load all available change artifacts**
   ```bash
   openspec instructions apply --change "<name>" --json
   ```
   Read every available artifact file listed in `contextFiles` (for example, `proposal.md`, delta `specs/`, `design.md`, and `tasks.md`, or their schema equivalents). Artifact IDs come from the active schema, so identify spec files as those whose `artifactPaths.<id>.outputPath` is under `specs/` rather than assuming the ID is `specs`.

   Treat apply `state` and `instruction` as context only, not a scope verdict. Ignore `lifecycle` and `lifecycleError` in this response. Do not run lifecycle actions.

   If no usable artifacts exist or files cannot be read, record the exact missing or unreadable paths. You can still list the git diff, but mark scope classification as **Not verified** for any judgment that depends on missing evidence.

4. **Collect the git diff (working tree and branch diff)**

   Code changes live in the current repository even when `--store <id>` points specs at a separate store repository. Run read-only git commands in the current repository:

   - Confirm this directory is inside a git work tree:
     ```bash
     git rev-parse --is-inside-work-tree
     ```
     Require exit code 0 **and** exact output `true` (a bare repository exits 0 while printing `false`). Otherwise, mark the scope check as **Not verified (not a git work tree)** and stop without claiming a clean diff.

   - Resolve the base branch for the committed branch diff:
     - If the user named a base branch or ref, use it.
     - Otherwise try the remote default branch tracking ref, falling back to local `main` (and `master` only if `main` does not exist) only when no remote default resolves:
       ```bash
       git symbolic-ref --quiet --short refs/remotes/origin/HEAD
       ```
       If that outputs `origin/<branch>`, verify and use `refs/remotes/origin/<branch>` (do not assume a local `<branch>` exists):
       ```bash
       git rev-parse --verify --quiet "refs/remotes/origin/<branch>"
       ```
       If `origin/HEAD` does not resolve (or that remote-tracking ref does not exist), check local `main`, then `master`:
       ```bash
       git rev-parse --verify --quiet main
       git rev-parse --verify --quiet master
       ```
     - If no base ref resolves, mark **Branch diff** as **Not verified (<reason>)** and still inspect the working tree. Detached `HEAD` is valid for `git diff "<base>...HEAD"` whenever `<base>` resolves.

   - Collect working tree changes (unstaged, staged, and untracked):
     ```bash
     git status --short -uall
     git diff --stat
     git diff
     git diff --cached --stat
     git diff --cached
     ```
     Inspect untracked files directly (read-only) when they are text files; note binary or unreadable untracked files without modifying or deleting them.

   - Collect committed branch changes against the resolved base branch:
     ```bash
     git diff --stat "<base>...HEAD"
     git diff "<base>...HEAD"
     ```
     If HEAD equals or points to `<base>`, report that the committed branch diff against `<base>` is empty and still evaluate the working tree.

   - **Large, binary, rename, or generated diffs**:
     - For binary files or unreadable files, mark classification as **Not verified** with the reason.
     - For very large diffs, inspect `--stat` first and read hunks file by file (`git diff -- "<path>"`, `git diff --cached -- "<path>"`, `git diff "<base>...HEAD" -- "<path>"`). Any file whose hunks were not inspected must be marked **Not verified (diff not inspected)** rather than assumed in scope.
     - Treat OpenSpec's own artifacts under `openspec/changes/<name>/` (and main specs synced by the change) as part of the change itself rather than unrelated code creep; still flag unrelated changes under `openspec/changes/<other>/` or unrelated specs.

   - If both the working tree (including untracked files) and the branch diff against `<base>` are empty, report that no changes were found in either baseline and name the base ref checked.

5. **Classify every changed file and hunk against the artifacts**

   For each changed file (from `staged`, `unstaged`, `untracked`, and/or `branch`), examine its hunks against the proposal scope, non-goals, delta specs (including ADDED, MODIFIED, REMOVED, and RENAMED entries), design decisions, and tasks. Respect intentional omissions such as `skip_specs: true`, optional design documents, and schemas without task tracking.

   Assign one classification per file:
   - **In scope**: Directly implements a requirement, scenario, design decision, or task from the change artifacts.
   - **Adjacent / supporting**: Tests, exports, types, wiring, docs updates, or generated outputs required by an in-scope edit. Name the in-scope change that depends on it.
   - **Out of scope**: Unrequested refactors, unrelated bug fixes, speculative helpers, unused imports/formatting churn, stray files, or behavior changes not covered by any artifact (including changes listed as non-goals).
   - **Not verified**: Binary, unreadable, or uninspected files, or files that cannot be evaluated because required artifacts are missing or unreadable.

   **Mixed files**: If a single file contains both in-scope (or adjacent/supporting) hunks and out-of-scope hunks, classify the file as **Out of scope (mixed hunks)** in the summary table and list **only** the out-of-scope hunk(s) in the details section so in-scope edits are not recommended for revert.

6. **Generate the scope verification report**

   ```markdown
   ## Scope Verification Report: <change-name>

   ### Summary
   | Metric | Value |
   |--------|-------|
   | Diff baseline | working tree + branch vs `<base>` |
   | Changed files | N |
   | In scope | A |
   | Adjacent / supporting | B |
   | Out of scope | C |
   | Not verified | D |

   ### File Classification
   | File | Source | Classification | Basis / Notes |
   |------|--------|----------------|---------------|
   | `path/to/file.ts` | branch, unstaged | In scope | Implements requirement X / task Y |
   ```

   Use `staged`, `unstaged`, `untracked`, and/or `branch` in the Source column.

   **Out-of-Scope Items** (include every **Out of scope** file and every out-of-scope hunk of a **mixed hunks** file):
   - File path and line range: `path/to/file.ts:123-145`
   - **Hunk summary**: Concise description of what the hunk changes
   - **Why out of scope**: Specific mismatch with proposal, specs, design, or tasks (or explicit non-goal)
   - **Recommendation**: Choose one — **revert**, **split into a separate change**, or **update the proposal** (or specs/tasks if the extra work was intentional)

   **Not Verified** (omit if empty):
   - List each unverified file or skipped baseline check with its specific reason.

   **Final Assessment**:
   - If out-of-scope items exist: "X out-of-scope item(s) found (including Y mixed-file hunk(s) if any). Review recommendations before archiving." Also list any not-verified items or skipped checks with their reasons.
   - If no out-of-scope items exist and any check or file was not verified: "No out-of-scope changes found in the checks that ran. <item(s)> not verified: <reason>." Do not claim the diff is clean.
   - If no out-of-scope items exist, nothing was not verified, and changes were found: "All N changed file(s) are in scope or adjacent/supporting. No out-of-scope changes found."
   - If no changes were found and both baselines ran: "No changes found in the working tree or branch diff against `<base>`."

**Scope Heuristics**

- **Evidence over guesses**: Base every classification on concrete artifact text and actual diff hunks; quote requirement or task titles when helpful.
- **Avoid false positives on necessary wiring**: Type updates, barrel exports, parity hashes, generated artifacts, and tests needed for an in-scope edit are **Adjacent / supporting**, not out of scope.
- **Flag silent expansions**: New dependencies, unrelated file formatting, opportunistic refactors, or extra public options not named in artifacts are **Out of scope**.
- **Read-only discipline**: Report recommendations only; never apply reverts or edits yourself.
