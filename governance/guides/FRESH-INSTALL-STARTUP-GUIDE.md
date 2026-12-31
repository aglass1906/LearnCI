# Fresh Install & Project Startup Guide

> **Audience:** Project operators and AI coding assistants starting a new governed project  
> **Index:** [`docs/governance/governance/user-guides/README.md`](README.md)  
> **Operating rules:** [`AGENTS.md`](../../../AGENTS.md)  
> **Command reference:** [`GOVERN-COMMANDS.md`](GOVERN-COMMANDS.md)

Use this guide to put Git in place, install Agent OS Governance, create a first set of linked project documents, and refine them as you learn about the people the project serves.

## 1. Put the Project in Git

Run these commands from the project directory. If it is already inside a Git repository, use that repository and do not initialize a nested one.

```bash
git rev-parse --show-toplevel
git status --short
```

If `git rev-parse` says this is not a repository, initialize Git. Add a README if the directory has no files, then make the initial commit:

```bash
git init
# If the project directory is empty:
printf '# Project Name\n' > README.md
git add -A
git commit -m "chore: initialize project"
```

If Git reports that there is nothing to commit, inspect `git status` and confirm the repository already has a commit. A remote is optional for local setup; add one when the project is ready to share. Keep the governance files, project specifications, source, and tests in this same project repository.

## 2. Bootstrap Governance

Run the bootstrap script from an Agent OS Governance checkout, or use `govern.py` from that checkout. Replace the example path and name with the actual project values.

```bash
python3 /path/to/agent-os-governance/scripts/bootstrap_governance.py \
  /path/to/project --name "Project Name"
```

Equivalent CLI command from the governance checkout:

```bash
./govern.py bootstrap-project --target /path/to/project --name "Project Name"
```

Bootstrap installs the project operating guide, templates, documentation folders and indexes, scaffolding commands, status dashboard, and `.governance` stamp. On a fresh install the stamp must contain:

```yaml
lifecycle_phase: pre-release
```

Check it from the project root:

```bash
cd /path/to/project
grep '^lifecycle_phase:' .governance
```

If a project already has a configured lifecycle phase and is being bootstrapped again, the bootstrapper preserves it. Set a later phase only after making that project decision, with `./govern.py set-lifecycle-phase --phase <phase>`.

### Copy-ready bootstrap prompt

```text
Help me install Agent OS Governance into my project.

First confirm the project name and the absolute path to the project repository. Check that this directory is the intended Git repository, has an initial commit, and is not accidentally nested inside a different project. Do not create a remote unless I ask.

Use the governance checkout available at <GOVERNANCE_CHECKOUT> and run:
python3 <GOVERNANCE_CHECKOUT>/scripts/bootstrap_governance.py <PROJECT_PATH> --name "<PROJECT_NAME>"

Follow the bootstrap output. Then inspect the target project's AGENTS.md and treat it as the operating rules for all further work in that project. Confirm the required governance files and `govern.py` commands exist. Read .governance and verify lifecycle_phase is pre-release for a fresh install; if it is an existing project with a configured phase, report the preserved value. Do not silently change a configured phase.

Confirm that `govern.py` exists and is executable on Unix-style systems. Summarize the installed files, the lifecycle phase, the Git repository state, and any bootstrap errors. Do not start implementing product features yet.
```

For a portable governance kit, use the `INSTALL.md` included in the kit. It provides the equivalent command for the extracted kit directory.

## 3. Create the First Project Documents

From the project root, start with the project's idea, desired outcome, and intended clients or users. The discovery prompt below asks the AI to fill important gaps before it writes documents.

During this initial discovery period, capture the work in the first numbered Epic. If bootstrap created Epic 0 (Walking Skeleton), decide whether to reshape that starter Epic around the project's foundation and discovery work or leave it as infrastructure work and create the next Epic. If bootstrap used `--no-epic0`, use the next available numeric Epic ID. “Phase 0” describes this early planning period; it is not a separate status or work-breakdown level.

### Copy-ready Phase 0 discovery and document prompt

```text
Help me turn this project idea into its first governed planning documents. Work in the current project repository and follow its AGENTS.md. Read the relevant templates and governance/guides/GOVERN-COMMANDS.md first.

Start by interviewing me. Ask a small, ordered set of questions about:
- the project idea and problem it solves;
- the project's goal and what a useful first release should let someone do;
- intended clients, customers, operators, and other users, including what we know and what remains uncertain;
- constraints, risks, existing systems or documents, and success measures;
- technical choices that are already decided versus choices that need research.

Do not invent client research, requirements, success measures, or architecture. Mark unknowns as open questions or assumptions with an owner or next step. After I answer, summarize the facts and remaining questions for me to correct before scaffolding documents.

Then create the first linked document set with the repository's `govern.py` scaffolds, choosing unused IDs and a consistent slug:
1. Create a PRD with `./govern.py new-prd --slug <slug> --title "<title>"`.
2. Create or adapt the first numbered Epic with `./govern.py new-epic --slug <slug> --title "<title>" --horizon now`.
3. Create a feature Design Spec with `./govern.py new-design-spec --slug <slug> --title "<title>"`.
4. Create an ADR with `./govern.py new-adr --slug <slug> --title "<title>"` only if the project needs a durable decision about a significant architecture choice. Do not create an empty or speculative ADR.
5. Add Story specs with `./govern.py new-story --epic-id <epic-id> --slug <slug> --title "<title>"` only for independently testable user or operator outcomes that are concrete enough to plan.

Use the scaffolded files as the starting structure, then fill them with the agreed facts. Link the PRD, Epic, Design Spec, any warranted ADR, and Stories in both directions where the fields and templates support it. Preserve template sections and required frontmatter. Update each modified document's folder README index with a useful summary if the scaffold did not already add one. Do not edit docs/governance/STATUS.md or other generated views by hand. Run `./govern.py sync-status`, then `./govern.py lint-docs`, and report the files, links, open questions, and command results. Do not commit until I review the documents.
```

Use the actual IDs and paths shown by each scaffold command. The PRD is the product requirement record, the Epic groups the initiative and its Stories, and the Design Spec describes the feature or system design. An ADR records a significant decision and its reasoning; it is not required for every project or every Epic.

## 4. Refine the Idea and Documents

The first drafts are working documents. Edit them yourself or ask an AI assistant to revise them. Keep user needs and verified facts clear, and retain unresolved assumptions as questions instead of presenting them as facts.

### Copy-ready refinement prompt

```text
Review the project PRD, Epic, Design Spec, ADRs, and Stories in this repository against the project idea and the information I have provided. Follow AGENTS.md and the canonical templates.

Before editing, report gaps, contradictions, unsupported assumptions, unclear user/client needs, missing success criteria, and decisions that need research or an ADR. Ask me about material uncertainties. Do not fabricate answers or broaden the agreed goal.

After I answer, edit the relevant documents in place. Keep frontmatter valid, preserve required sections, update cross-links and each affected folder README index, and use the repository's `govern.py` scaffolds for any new governed documents. Do not hand-edit generated status views; run `./govern.py sync-status` after Story changes and run `./govern.py lint-docs`. Summarize the changes and the questions that remain. Do not commit without my review.
```

For governed facts such as Story status, Story release, Epic horizon, or lifecycle phase, use the validated `./govern.py set-*` commands documented in [`GOVERN-COMMANDS.md`](GOVERN-COMMANDS.md). Edit document content directly when you are changing the actual requirements or design narrative.

## 5. Create Project-wide `DESIGN.md` When Users Are Clear

Once intended clients and users are known well enough to make meaningful interaction and layout choices, create the project-wide design rules file:

```bash
./govern.py new-design
```

This creates root `DESIGN.md` from the canonical template and refuses to overwrite an existing file. Fill it with verified user context, accessibility needs, product principles, layout rules, reusable component conventions, and a dated Decision Log. If `DESIGN.md` already exists, review and edit it instead of running the scaffold again.

`DESIGN.md` contains rules that apply across the project. A feature-level Design Spec contains the detailed design for one feature or subsystem. Keep both where useful, link the feature Design Spec from its Epic and Stories, and record any new project-wide design decision in the `DESIGN.md` Decision Log.

## 6. Review and Start Work

Before implementation:

1. Confirm the project Git repository and initial commit are in place; add a remote when the team is ready to collaborate.
2. Review the PRD, first Epic, Design Spec, and any ADRs with the people who own the project and understand its clients.
3. Make sure each planned Story has one testable user or operator outcome, concrete acceptance criteria, and useful verification steps.
4. Run `./govern.py sync-status` after Story changes and `./govern.py lint-docs` after editing governed documents.
5. Commit reviewed work with the required `Story: X.Y` trailer when the commit advances a Story.

The full scaffold command reference is [`GOVERN-COMMANDS.md`](GOVERN-COMMANDS.md). The governance framework itself is described in [`15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md`](./15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md).


## Separate governance engine assets from project documents (Story 1.59)

The root `.governance` file records two independent roots: `engine_dir` for the
updateable governance framework and `project_docs_dir` for project-owned records.
Fresh installations use `engine_dir: governance` and
`project_docs_dir: docs/governance`. Engine scripts, templates, dashboard source,
and framework guides are under the engine root. Epics, Stories, ADRs, PRDs,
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
collisions. Resolve each ambiguous path using repeatable `--include` or `--exclude`
options, then run the same command with `--apply`. Excluded files remain in place
for manual review. Do not change the stamp paths by hand before applying the move.

The durable `.governance-directory-transaction.json` journal records original
contents and recovery state. Keep it until verification. If interrupted, use
`./govern.py migrate-directories --resume --apply`; to undo, use
`./govern.py migrate-directories --rollback --apply`. Recovery refuses intervening
edits rather than overwriting them. A repeated successful migration is a no-op.