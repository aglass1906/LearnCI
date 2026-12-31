# `govern.py` Command Guide

> **Audience:** AI Agents, Software Architects, Engineering Leads & Developers
> **Project guide index:** [`docs/governance/governance/user-guides/README.md`](../../docs/governance/user-guides/README.md)
> **Governance Standard:** [`15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md`](./15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md)
> **Operating Guide:** [`AGENTS.md`](../../AGENTS.md)

This guide documents the standard-library-only `govern.py` command line. The filename is retained for link compatibility with already-governed projects; Make is no longer required. On Unix-style systems bootstrap installs the script with its executable bit set, so examples use `govern.py`. `python3 govern.py` is equivalent and works on every platform with Python 3.

## 1. Command Model

Run `./govern.py help` for the command list or `./govern.py <command> --help` for command-specific arguments. Options use normal CLI syntax (`--story 31.2`) rather than Make variables (`STORY=31.2`). Commands resolve templates and implementation scripts relative to `govern.py`, so run them from the governed repository.

`./govern.py --version` reports the Suite name and version from the local `.governance` stamp. `./govern.py --info` reports that Suite identity, the independent `govern.py` module version, Python requirement, and the stamp's source commit. These options do not contact GitHub or infer a version from Git.

The CLI preserves the governance invariants: scaffolds refuse to overwrite files, generated status views are never edited by hand, governed facts pass through the validated editor, and all commands return non-zero on failure.

## 2. Quick Reference

| Command | Purpose |
|---|---|
| `./govern.py help` | List commands. |
| `./govern.py --version` | Show the Suite version recorded in `.governance`. |
| `./govern.py --info` | Show Suite, facade-module, Python, and source-commit information. |
| `./govern.py migrate-directories [--engine-dir PATH] [--project-docs-dir PATH] [--include PATH\|--exclude PATH] [--apply]` | Preview or apply a guarded engine/project-document relocation; see the migration section below for ownership decisions and recovery. |
| `./govern.py new-idea --slug SLUG --title TITLE` | Scaffold a back-of-napkin Idea scratchpad using the next available ID. |
| `./govern.py new-prd --slug SLUG --title TITLE` | Scaffold a PRD using the next available ID. |
| `./govern.py new-epic --slug SLUG --title TITLE [--horizon now\|near\|far]` | Scaffold an Epic and its `stories/` directory using the next available ID. |
| `./govern.py new-story --epic-id EPIC --slug SLUG --title TITLE [--release Rn] [--type story-issue\|story-bug]` | Scaffold the next numbered Story; type defaults to `story-spec`, with optional issue and bug classifications. |
| `./govern.py resolve-document-identities` | After a pull, reconcile returning or colliding workspace-qualified and shared Story IDs. |
| `./govern.py migrate-document-ids [--report PATH] [--apply] [--resume\|--rollback]` | Preview or transactionally migrate legacy governed document IDs and references; defaults to a read-only plan. |
| `./govern.py new-adr --slug SLUG --title TITLE` | Scaffold an ADR using the next available ID. |
| `./govern.py new-design-spec --slug SLUG --title TITLE` | Scaffold a numbered feature Design Spec. |
| `./govern.py new-ux-design --slug SLUG --title TITLE` | Scaffold a numbered UX Design document. |
| `./govern.py new-design` | Create root `DESIGN.md`; refuse to overwrite it. |
| `./govern.py new-handoff --epic-id EPIC` | Scaffold an Epic handoff using the next available ID. |
| `./govern.py new-pr --slug SLUG --title TITLE` | Scaffold a numbered PR completion report. |
| `./govern.py dashboard` | Rebuild `docs/governance/governance/dashboard/status-dashboard.html`. |
| `./govern.py dashboard-edit [--port N] [--no-open]` | Serve the editable dashboard on `127.0.0.1`. |
| `./govern.py sync-status` | Regenerate `docs/governance/STATUS.md`, Roadmap generated content, and the dashboard. |
| `./govern.py lint-docs [--epic N] [--status STATUS] [--target KIND]` | Audit generated status and template drift. |
| `./govern.py diff-docs [...]` | Preview reconciliation as a unified diff. |
| `./govern.py sync-docs [...]` | Apply non-destructive template reconciliation. |
| `./govern.py update-governance [--target PATH] [--remote OWNER/REPO] [--branch BRANCH] [--source PATH\|--archive ZIP] [--force-tooling] [--include PATH\|--exclude PATH] [--resume\|--rollback]` | Update a governed project from GitHub, a local checkout, or an offline kit. Without `--target`, updates the current project. |
| `./govern.py governance-version` | Show installed release and source information without network access. |

## 3. Scaffolding Examples

```bash
./govern.py new-idea --slug offline-sync --title "Offline Sync"
./govern.py new-prd --slug member-portal --title "Member Portal & Billing"
./govern.py new-epic --slug notifications --title "In-App Notifications" --horizon now
./govern.py new-story --epic-id <epic-id> --slug delivery --title "Notification Delivery" --release R1
./govern.py new-story --epic-id <epic-id> --slug flaky-retry --title "Flaky Retry" --type story-issue
./govern.py new-story --epic-id <epic-id> --slug duplicate-notice --title "Duplicate Notice" --type story-bug
./govern.py new-adr --slug use-sse --title "Use Server-Sent Events"
./govern.py new-design-spec --slug notifications --title "Notification Experience"
./govern.py new-ux-design --slug notifications --title "Notification UX"
./govern.py new-handoff --epic-id <epic-id>
./govern.py new-pr --slug notification-delivery --title "Notification Delivery"
./govern.py next-id adr
./govern.py next-id story --epic-id <epic-id>
```

Scaffold commands and `next-id` use one Python allocator. It scans current document filenames recursively under the configured documentation root and reachable Git history, including archived, deleted, and renamed historical filenames. Gaps are not reused. Story numbering advances within the selected parent Epic; other prefixes advance independently. `next-id` prints a four-digit number without creating a file and requires `--epic-id` for Stories. Allocation fails rather than guesses if Git history is unavailable, the repository is shallow, a matching filename is malformed, or the four-digit range is exhausted. Every numbered type uses a workspace-qualified working ID, shared IDs without the workspace token, and `origin_workspace_id` provenance. Run `resolve-document-identities` after a pull; it resolves only proven same-type collisions, retains same-origin identities, allocates replacements through the same allocator, and reports uncertain cases without editing them. Equal numbers across different types do not collide. `DESIGN.md` remains a fixed-name singleton. Old explicit ID arguments are removed in this pre-release CLI. Slugs use lowercase letters, numbers, and hyphens. Story `--release`, when supplied, must look like `R1`. Every scaffold reconciles the new file and updates its folder index.

`new-story` supports optional `--type story-issue` and `--type story-bug` values for teams that want to classify tracked issues or bugs as Stories. If omitted, the document uses `type: story-spec`. All three types share the same Story ID, filename, Epic, status, release, dependency, and verification lifecycle; type is never inferred from the title or content.

### Migrating existing document IDs

`migrate-document-ids` discovers governed Epic, Story, ADR, PRD, Idea, Feature Design Spec, UX Design, Handoff, and PR documents under the configured documentation root. It leaves `DESIGN.md`, architecture and user-guide files, templates, and already canonical documents unchanged. The default command prints a deterministic mapping and performs no repository writes. When this Git checkout has no workspace token, the preview proposes one in memory and uses it to plan local working IDs; it does not write Git metadata. Use `--report PATH` to save the mapping, proposed workspace ID, source-content hashes, and unresolved references as JSON. This command migrates legacy names toward the workspace-qualified local working form; it does not convert local files to the shared checked-in form. No dedicated local-to-shared conversion command is currently available.

Review the complete plan before applying. To require an apply to match a previously reviewed report, pass that same existing report path with `--apply`; a changed mapping, source content, unresolved-reference list, or a different workspace token makes the report stale and refuses the migration. Applying a plan initializes a missing workspace token in this checkout's Git directory using the exact proposed value; it reuses a valid existing token. The token participates in the transaction: rollback removes only a token created by that transaction, and resume retains it. `--apply` without an existing report still runs a complete preflight and staged validation before publishing. The transaction rewrites IDs, workspace provenance, frontmatter identities, Markdown links, Epic Story tables, and README index links; then it regenerates status and dashboard views and runs documentation lint. It converts existing numbered types to workspace-qualified working filenames while preserving their numeric sequences and valid workspace tokens. Legacy unnumbered prefix-only design documents are assigned the next unused sequence from current files and Git history. Ambiguous references, duplicate destination paths or IDs, and existing destinations fail closed.

An interrupted apply leaves `.governance-document-ids-transaction.json` for recovery. Do not edit or remove the journal. Resume after confirming the source files remain unchanged, or restore the originals with rollback:

```bash
./govern.py migrate-document-ids --resume --apply
./govern.py migrate-document-ids --rollback --apply
```

Successful apply and rollback remove the journal. Git history is never rewritten; the migration only changes the current working tree.

## 4. Governed-Fact Editing

Do not hand-edit governed status, release, dependency, rank, branch, integration target, review URL, horizon, override, project-name, or lifecycle fields. Use:

```bash
./govern.py set-story-status --story 31.2 --status in_progress
./govern.py verify-story --story 31.2 --by "Operator Name" [--outcome pass|revise]
./govern.py complete-story --story 31.2 --integration-commit <sha> --checks "pytest -q" --merge-authorized-by "Operator Name" [--integration-mode ancestry|squash|rebase --integration-evidence "..."]
./govern.py set-story-deps --story 31.3 --depends-on 31.1,31.2
./govern.py set-story-release --story 31.3 --release R1
./govern.py set-story-rank --story 31.3 --rank 1500
./govern.py set-story-tracking --story 31.3 --branch agent/story-31-3-delivery --target-branch release/next --review-url https://gitlab.example/group/project/-/merge_requests/4
./govern.py set-epic --epic 31 --horizon now
./govern.py set-epic-override --epic 21 --status archived
./govern.py set-spec-status --spec GOVERNANCE-TOOLING-ARCHITECTURE --status living
./govern.py set-adr-status --adr 17 --status accepted
./govern.py set-idea-status --idea 1 --status exploring
./govern.py set-release --id R1 --name MVP --timeframe Q4-2026 --goal "First usable release"
./govern.py set-release --id R1 --target-branch release/1.x
./govern.py set-release-settings --active-release R1 --default-target-branch integration
./govern.py set-project-name --name "Agent OS"
./govern.py set-feature-branches --enabled true|false
./govern.py set-lifecycle-phase --phase pre-release
```

`set-story-tracking` validates Git branch names and an optional credential-free `http(s)` review URL before writing the Story's `branch:`, `target_branch:` and `review_url:` frontmatter together. Story target precedence is Story override, branch mapped to the assigned Release, then the project default. The dashboard identifies the selected source. Planned-Story prompts include the active Release as context but never change a Story's explicit `release:` assignment; when no target is configured, they tell the agent to ask the operator and never infer `main` or `master`. `set-release` edits the ordered JSON catalog at `<project_docs_dir>/backlog/releases.json`; `set-release-settings` sets its active Release and default target branch (`none` clears either). `ROADMAP.md` is a generated view. Saving release or tracking settings never creates a branch, pushes, opens a review or merges. The planned-Story prompt names branches `<prefix>/story-X-Y-short-name`. Set the optional `story_branch_prefix` in `.governance` to choose the project default; when it is absent, each AI agent chooses its model name (for example, `claude` or `codex`). Set `use_feature_branches: false` in `.governance` or use `./govern.py set-feature-branches --enabled false` (also available in dashboard **Settings**) to omit feature-branch setup and tracking instructions from planned-Story prompts. The setting defaults to `true`. With feature branches disabled, close-out does not require or create a Story branch; it uses the resolved integration target and existing Story commits, and stops if their source cannot be identified safely. Prompts direct agents to check `git status --short` and `git worktree list --porcelain`, use the current checkout when no unrelated uncommitted changes or conflicting concurrent task exists, and isolate only when existing work could be disrupted. They do not create worktrees by default. With feature branches disabled, a detached worktree can isolate work without creating a Story branch.

`verify-story` is operator-only: a pass moves `in_review` to `closing`, records who verified which Git revision and the date, and does not merge or complete the Story. A revision request returns it to `in_progress`. Agents stop at `in_review`.

`complete-story` is the gated completion command. It requires a Story in `closing`, recorded operator verification, an effective target branch containing the supplied integration commit, passing final checks and the operator name for the integration record. The copied close-out prompt is the operator's explicit integration authorization; `--merge-authorized-by` records who authorized it. The effective target uses the Story override, then its assigned Release target, then the project default; a Story does not need its own target when one of those lower-level settings applies. Verification is recorded once; completion does not compare Story-file digests or rescan changed paths for a second review gate. `--checks` is an argument vector (for example `"pytest -q"`), run without a shell in a disposable detached worktree at the integration commit; nonzero exit refuses completion and leaves the Story in `closing`. The default ancestry mode supports direct and merge-commit integration. Squash or rebase mode requires explicit evidence mapping the reviewed revision to the integration commit. A branch or optional review URL alone never proves integration. A Story becomes Done and unblocks dependents only after this gate succeeds.

Use `none` where the underlying field supports clearing (Story dependencies, Story release, Story rank, and Epic override). These commands never commit or push.

## 5. Reconciliation, Dashboard, and Updates

```bash
./govern.py sync-status
./govern.py lint-docs
./govern.py diff-docs --epic 30
./govern.py sync-docs --target stories --status in_progress
./govern.py dashboard
./govern.py dashboard-edit --port 8765
./govern.py governance-version
./govern.py update-governance
./govern.py update-governance --remote aglass1906/agent-os-governance --branch feature/govern-v2
./govern.py update-governance --target ../another-project --source ../agent-os-governance
./govern.py update-governance --target ../another-project --source . --force-tooling
./govern.py update-governance --target ../another-project --archive ./dist/agent-os-governance-kit.zip
./govern.py update-governance --target ../older-project --source .
./govern.py update-governance --target ../older-project --remote aglass1906/agent-os-governance --branch feature/govern-v2 --exclude docs/notes.md
./govern.py update-governance --target ../older-project --source . --resume
python3 governance/scripts/repair_governance.py --target ../older-project --archive ./dist/agent-os-governance-kit.zip --force-tooling
```

`--remote` accepts either `owner/repository` or a GitHub HTTPS/SSH repository URL (for example, `https://github.com/aglass1906/agent-os-governance.git`). The updater normalizes these to `owner/repository` before constructing GitHub URLs and storing the source in `.governance`. Pass the branch separately with `--branch`; do not include the GitHub website URL's `/tree/<branch>` suffix in `--remote`.

Supported reconciliation targets are `stories`, `epics`, `backlog`, `design-specs`, `adrs`, `prds`, `ideas`, `handoffs`, `all`, and `all-docs`. `update-governance` reads `source` and `branch` from the target's `.governance`, reports release notes, refreshes canonical files, preserves project-owned documents and Makefiles, ensures `govern.py` is executable on Unix, and rebuilds the dashboard. `--target PATH` selects an existing governed destination (relative paths are resolved from the caller's current directory); omitting it keeps the current-directory behavior. `--source PATH` reads a local governance checkout and `--archive ZIP` reads a portable kit without network access. These source options are mutually exclusive with each other. Explicit `--remote` and `--branch` may still set the target's recorded source while local content is applied. Archive paths are validated before target writes; target and local source trees may not overlap. For stamps older than release `2026-11-06.3` that omit directory settings, the updater uses the historical `docs/governance`/`governance/scripts` layout when those directories exist, then records both settings in the upgraded stamp. Newer stamps with missing settings are reported as malformed instead of being guessed. The target's project settings and local modification protection remain in force.


A GitHub update records the downloaded commit in `.governance` and keeps scripts executable. A launcher older than release `2026-12-01.1` cannot pass the commit on its first update to that release; run `update-governance` once more to record it and to restore any permissions an earlier update removed.

### Story metadata in mixed commits

When a commit changes a referenced Story's specification only in its frontmatter or title/status/link header before Section 1, that Story reference is planning evidence. The engine applies this per Story, so unrelated implementation files in the same commit do not turn a planning metadata update into delivery evidence. When a metadata-only update resets a Story to `planned`, older delivery evidence for that Story is retired; newer evidence still counts. Other Story references retain the commit's path-based classification. No project setting is needed.

The installed launcher's `update-governance` command hands off to the updater from the selected source before changing the target. `--source PATH` selects a local checkout; `--archive ZIP` selects an offline package. They are mutually exclusive. `--remote OWNER/REPO` (or a GitHub URL) and `--branch BRANCH` fetch the selected branch; the launcher first downloads its GitHub archive and falls back to `git clone`. With no source arguments, it uses the target stamp's recorded source and branch, defaulting to the published repository and `master` when absent. A supplied `--remote` can also record provenance while applying local source or archive content.

To bootstrap a target whose launcher predates this handoff, run the **current** governance launcher's command and name the old project with `--target`, for example `./govern.py update-governance --target ../older-project --source .`. An older target launcher cannot call handoff code it does not contain. After this update replaces the target's launcher, future updates can be started there as usual.

If the target launcher is missing, too old to parse the command, or cannot import its scripts, run `python3 governance/scripts/repair_governance.py --target PATH` from a current checkout or extracted kit. This one-shot runner invokes the current package launcher and never imports target-side governance Python before repair. It accepts the same source, archive, remote/branch, ambiguity, force-tooling, and recovery options as `update-governance`; with no source argument, the target's recorded source and branch are used.

For older installations that record `docs_dir` and `scripts_dir`, the selected updater plans and applies the move to `project_docs_dir` and `engine_dir` during the same update; do not run a separate `migrate-directories` command first. If ownership is ambiguous, the updater lists the affected paths and stops before writes. Review each path and rerun with `--include PATH` or `--exclude PATH`. `--resume` and `--rollback` recover the update's directory-migration transaction from the journal. If the preceding run came from a source, archive, or remote, use that same selected source when invoking recovery so its updater has the recovery support.

`--force-tooling` allows the updater to replace locally modified copies of `govern.py` and scripts listed in the distribution manifest. The usual update rules still apply to templates, guides, project documents, custom scripts, migration decisions, and recovery safeguards. Source and target trees must not overlap.

## 6. Framework Repository Commands

These commands exist for contributors to this governance repository:

```bash
./govern.py test
./govern.py bootstrap-project --target /path/to/project --name "Project Name"
./govern.py package-kit [--dest /path/to/folder]
```

`bootstrap-project` installs `govern.py`, the implementation scripts, templates, guides, dashboard assets, and `.governance` stamp. It does not create or alter a project Makefile.


## Separate governance engine assets from project documents (Story 1.59)

The root `.governance` file records two independent roots: `engine_dir` for the
updateable governance framework and `project_docs_dir` for project-owned records.
Fresh installations use `engine_dir: governance` and
`project_docs_dir: docs/governance`. Engine scripts, templates, dashboard source,
and framework guides are under the engine root. Epics, Stories, ADRs, PRDs, Ideas,
architecture, design specs, history, generated status, and generated dashboard
output are under the project-documents root. Keep `govern.py` and `.governance`
at repository root. Both configured directories must be safe, non-overlapping,
root-relative paths; nested paths and spaces are supported.

For an installation from the previous `docs_dir` / `scripts_dir` layout, use the
one-shot migration before running `update-governance`. First preview the split:

```bash
./govern.py migrate-directories --engine-dir governance --project-docs-dir docs/governance
```

Review the inventory and hashes. The migration classifies known engine assets and
governed project records; it stops on files with ambiguous ownership or destination
collisions. Common operating-system metadata is ignored automatically: macOS
`.DS_Store`, `.AppleDouble`, `.LSOverride`, and `._*`; Windows `Thumbs.db`,
`ehthumbs.db`, and `desktop.ini`; Linux `.directory` and `.nfs*`; and the metadata
directories `.AppleDouble`, `.fseventsd`, `.Trashes`, `.Trash-*`, `$RECYCLE.BIN`,
`System Volume Information`, and `lost+found`. These paths remain in place and do not
appear as ambiguous. Use `--include PATH` only if you intentionally need to migrate
one of them. Resolve other ambiguous paths using repeatable `--include` or `--exclude`
options, then run the same command with `--apply`. Excluded files remain in place
for manual review. Do not change the stamp paths by hand before applying the move.

The durable `.governance-directory-transaction.json` journal records original
contents and recovery state. Keep it until verification. If interrupted, use
`./govern.py migrate-directories --resume --apply`; to undo, use
`./govern.py migrate-directories --rollback --apply`. Recovery refuses intervening
edits rather than overwriting them. A repeated successful migration is a no-op.
