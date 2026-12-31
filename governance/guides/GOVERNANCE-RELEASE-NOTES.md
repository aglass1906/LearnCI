# Governance Release Notes

> **Audience:** Engineers and AI Coding Assistants who run `./govern.py update-governance` in a governed project  
> **Status:** Living Standard  
> **Project guide index:** [`docs/governance/governance/user-guides/README.md`](../../docs/governance/user-guides/README.md)  
> **Upgrade Prompt:** [`DOCUMENTATION-MIGRATION-PROMPTS.md` §7](DOCUMENTATION-MIGRATION-PROMPTS.md#7-prompt-u-upgrade-an-already-governed-project)

`./govern.py update-governance` updates engine-owned scripts, templates, dashboard source and framework guides. It preserves project documents, generated views and local engine customizations. Some releases require a one-time follow-up; this file lists those actions.

The project's `.governance` stamp records the last release it was updated to. Each `--update` prints the entries below that are newer than the stamp, then advances it. A project with no stamp sees every entry that needs action, once.

## How to read an entry

Every entry has a `## <version> — <title>` heading (the version is the release date, with `.N` for a second release the same day), a **Breaking** flag, and one or more **Action required** lines (or `none`). Entries are newest first. **Breaking: yes** means a project that does nothing will see `make lint-docs` fail or its own edits overwritten.

Contributors: add an entry here for any change to a distributed file (see `CANONICAL_GOVERNANCE_FILES` in `governance/scripts/bootstrap_governance.py`) that changes behavior a consumer project can observe.

---

## 2026-12-05.6 — Clean up integrated Story worktrees

- **Breaking:** no.
- **Action required:** none. After integration and final checks succeed, the close-out prompt removes only clean worktrees created exclusively for the Story task and its safely integrated local feature branch. It preserves the primary checkout, dirty or ambiguous worktrees, target branches and remote branches, and reports unsafe cleanup for operator action.

## 2026-12-05.7 — Classify metadata-only Story edits as planning evidence

- **Breaking:** yes for projects that used `non_delivery_commits` in `.governance`.
- **Action required:** none. The engine removes the obsolete key on update and automatically treats a Story reference as planning evidence when that Story's only specification changes are in frontmatter or its title/status/link header before Section 1. A metadata-only reset to `planned` retires older delivery evidence for that Story; newer evidence still counts. Other references keep path-based classification.

## 2026-12-05.8 — Respect feature-branch settings at close-out

- **Breaking:** no.
- **Action required:** none. Close-out prompts now honor `use_feature_branches` and resolve the integration target from the Story override, assigned Release, or project default. When feature branches are disabled, they do not require a Story branch and stop only when the integration source or target cannot be established safely.

## 2026-12-05.9 — Resolve completion targets from project settings

- **Breaking:** no.
- **Action required:** none. `complete-story` now uses the same effective target precedence as close-out prompts: Story override, assigned Release target, then project default. Stories no longer need a duplicated target branch when a Release or project default supplies it.

## 2026-12-05.10 — Streamline Story close-out gates

- **Breaking:** no.
- **Action required:** none. The copied close-out prompt is explicit integration authorization, so agents do not ask again. Completion relies on recorded operator verification, target integration and final checks; it no longer runs digest or changed-path review gates. Failed integration checks leave the Story in `closing`.

## 2026-12-05.5 — Add an AI handoff prompt for Close-out

- **Breaking:** no.
- **Action required:** none. Close-out Story cards and drawers now offer a copyable integration prompt that preserves the saved target and requires separate authorization before merging.
## 2026-12-05.4 — Gate Story completion on integrated delivery

- **Breaking:** yes.
- **Action required:** update governance, then use the new `planned → in_progress → in_review → closing → completed` lifecycle. Operator verification now enters Close-out; only `complete-story` can mark a verified Story complete after target integration, final-check evidence and separate merge authorization. Review Story statuses and prompts before adopting the new workflow.

The Kanban adds a Close-out column. Squash/rebase integrations require explicit mapping evidence; branch presence and review URLs alone do not prove completion.
## 2026-12-05.3 — Configure releases and integration targets

- **Breaking:** yes for projects that still edit the Releases table in `ROADMAP.md`.
- **Action required:** configure `<project_docs_dir>/backlog/releases.json` with `./govern.py set-release` and `./govern.py set-release-settings`; `ROADMAP.md` is now generated. Preserve Story `release:` assignments when defining the catalog.
- Adds the versioned JSON source of truth, active Release and target-branch settings, dashboard controls, resolved target/source display and planned-Story prompt context. Story target precedence is Story override, assigned Release branch, then project default. The JSON catalog is project-owned and is not part of the engine distribution manifest.
## 2026-12-05.2 — Give prompts a worktree decision rule

- **Breaking:** no.
- **Action required:** none. Planned-Story prompts check `git status --short` and `git worktree list --porcelain`; they direct agents to use the current checkout when no unrelated uncommitted changes or conflicting task exist, and to isolate work only when existing work could be disrupted. They do not create worktrees by default. When feature branches are disabled, a detached worktree can isolate work without creating a Story branch.
## 2026-12-05.1 — Toggle feature-branch instructions in Story prompts

- **Breaking:** no.
- **Action required:** none. `use_feature_branches` defaults to `true`; set it to `false` in `.governance`, use **Settings** in the editable dashboard, or run `./govern.py set-feature-branches --enabled false` to omit feature-branch setup and tracking instructions from planned-Story prompts. Workspace/worktree isolation advice remains independent.

Fresh installations write `use_feature_branches: true`. Existing installations without the setting continue to use the documented default until the operator disables it.
