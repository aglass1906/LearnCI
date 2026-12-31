#!/usr/bin/env python3
"""Bootstrap Agent OS Documentation & Planning Governance into any repository.

Sets up:
1. Standard categorized documentation layout:
   docs/{templates,backlog,architecture,design-specs,adr,history/handoffs}
2. Canonical starter templates (Epic, Story, ADR, Design Spec, Handoff)
3. Document-driven status dashboard generator & slide-over Markdown reader
4. Portable ``govern.py`` command line (scaffolding, editing, sync, lint, dashboard)
5. AI Agent governance rules (AGENTS.md)
6. Optional starter Epic 0 (Walking Skeleton)

Usage:
    python3 scripts/bootstrap_governance.py /path/to/target-repo --name "Project Name"
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import zipfile
from urllib.parse import quote
from pathlib import Path

import governance_stamp as stamp_lib
from workspace_ids import get_or_create_workspace_id

from governance_paths import GovernancePaths, repository_root

SOURCE_ROOT = repository_root(Path(__file__))
OWNERSHIP_FILE = '.governance-installed-files.json'


def render_installed_documents(target, excluded=(), fresh=False):
    from migrate_directories import rewrite
    paths = GovernancePaths.load(target)
    mapping = {target / rel: paths.destination(rel) for rel in CANONICAL_GOVERNANCE_FILES}
    mapping[target / 'docs'] = paths.docs
    mapping[target / 'scripts'] = paths.scripts
    mapping[target / 'engine'] = paths.engine
    mapping[target / 'docs' / 'templates'] = paths.templates
    mapping[target / 'docs' / 'dashboard' / 'status-dashboard.template.html'] = paths.engine / 'dashboard' / 'status-dashboard.template.html'
    mapping[target / 'docs' / 'dashboard' / 'status-dashboard.html'] = paths.docs / 'dashboard' / 'status-dashboard.html'
    mapping[target / 'docs' / 'user-guides'] = paths.engine / 'guides'
    mapping[target / 'docs' / 'architecture' / '15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md'] = paths.engine / 'guides' / '15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md'
    for rel in CANONICAL_GOVERNANCE_FILES:
        logical = target / rel
        destination = paths.destination(rel)
        if logical != destination:
            for parent in logical.parents:
                if parent == target:
                    break
                if parent.is_relative_to(target / 'docs'):
                    mapping[parent] = paths.docs / parent.relative_to(target / 'docs')
    for rel in CANONICAL_GOVERNANCE_FILES:
        file = paths.destination(rel)
        if rel in excluded or file.suffix != '.md' or not file.exists():
            continue
        original = file.read_text()
        rendered = rewrite(original, target / rel, file, mapping, target)
        if rendered != original:
            file.write_text(rendered)


def installed_hashes(target):
    path = target / OWNERSHIP_FILE
    if path.is_symlink():
        raise ValueError('Installed-file ownership inventory must not be a symlink')
    return json.loads(path.read_text()) if path.exists() else {}


def record_installed_hashes(target, preserved=()):
    hashes = installed_hashes(target)
    paths = GovernancePaths.load(target)
    for name in ("status-dashboard.html", "status-dashboard.template.html"):
        obsolete = paths.engine / "dashboard" / name if name.endswith(".template.html") else paths.docs / "dashboard" / name
        if obsolete.is_file() and not obsolete.is_symlink():
            digest = hashlib.sha256(obsolete.read_bytes()).hexdigest()
            owned = hashes.get("docs/" + name) == digest
            generated = name == "status-dashboard.html" and "Status & Architecture Dashboard" in obsolete.read_text(encoding="utf-8")
            if owned or generated:
                obsolete.unlink()
                hashes.pop("docs/" + name, None)
    for canonical in CANONICAL_GOVERNANCE_FILES:
        file = paths.destination(canonical)
        if canonical not in preserved and file.is_file():
            hashes[canonical] = hashlib.sha256(file.read_bytes()).hexdigest()
    (target / OWNERSHIP_FILE).write_text(json.dumps(hashes, sort_keys=True, indent=2) + '\n')




def print_step(msg: str) -> None:
    print(f"\033[1;32m==>\033[0m {msg}")


def print_info(msg: str) -> None:
    print(f"    {msg}")


AGENTS_SNIPPET_TEMPLATE = """# __PROJECT_NAME__ — AI Coding Assistant & Documentation Governance Guide

Welcome! This document provides core architectural rules and documentation governance guidelines for AI coding assistants working in the **__PROJECT_NAME__** repository.

---

## 1. Work Breakdown Taxonomy (Epic → Story → Task)
All work decomposition strictly follows this hierarchy:
* **Epic**: Major architectural capability or subsystem initiative. Authored at `docs/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`.
* **Story**: Cohesive vertical slice delivering an independently testable operator/user benefit (e.g. `Story 1.1`). Scoped under its parent Epic. Each Story is authored as an independent machine-readable specification at `docs/backlog/epic-<workspace>-####-<slug>/stories/STORY-<workspace>-####.####-<SLUG>.md`.
* **Task**: Concrete engineering work item (1 commit / 1 PR / 1 test file).
* 🚫 **PROHIBITION**: Never use "Slice", "Milestone", or ad-hoc sub-phase labels in roadmaps or status trackers. Always decompose Epics into numbered Stories (`Story X.1`, `Story X.2`), and Stories into concrete Tasks.

---

## 2. Document Scaffolding via `govern.py`
Always use the executable Python CLI to scaffold new documents:
* **New Idea**: `./govern.py new-idea --slug <slug> --title "<Title>"`
* **New PRD**: `./govern.py new-prd --slug <slug> --title "<Title>"`
* **New Epic**: `./govern.py new-epic --slug <slug> --title "<Title>"`
* **New Story**: `./govern.py new-story --epic-id <epic-id> --slug <slug> --title "<Title>" [--type story-issue|story-bug]`; omission uses `story-spec`.
* **New ADR**: `./govern.py new-adr --slug <slug> --title "<Title>"`
* **New Design Spec**: `./govern.py new-design-spec --slug <slug> --title "<Title>"`
* **New UX Design**: `./govern.py new-ux-design --slug <slug> --title "<Title>"`
* **New DESIGN.md** (UX and layout rules): `./govern.py new-design` (creates `DESIGN.md` at the root; never overwrites)
* **New Handoff**: `./govern.py new-handoff --epic-id <epic-id>`
* **New PR / Completion Report**: `./govern.py new-pr --slug <slug> --title "<Title>"`
* Numbered scaffold commands allocate the next ID by scanning current documentation and reachable Git history, including removed filenames. They fail on unreadable/shallow history, malformed matching names or exhausted four-digit sequences. Scaffolds create workspace-qualified local working IDs; unqualified shared IDs are canonical for checked-in documents and pull-request references. Retain `origin_workspace_id` when sharing a document. Existing documents remain readable, but explicit ID arguments are not accepted by the pre-release scaffold CLI.
  Example: local `STORY-ebe3ae-0005.0006` maps to shared `STORY-0005.0006`; both represent one document identity.
* There is no dedicated CLI command to convert a local file, its frontmatter, and its references to the shared form. `migrate-document-ids` normalizes legacy names toward the local working form; it is not a publishing or conversion command.
* **Sync Tracker**: `./govern.py sync-status` (regenerates `docs/STATUS.md` from the Story specs; never hand-edit it)
* **Rebuild Dashboard**: `./govern.py dashboard` (rebuilds `docs/dashboard/status-dashboard.html`)
* **Audit Docs**: `./govern.py lint-docs` (audits active specs against canonical templates)
* **Reconcile Docs**: `./govern.py sync-docs` (auto-aligns specs with templates non-destructively)
* **Edit Governed Facts**: use the matching `./govern.py set-*` or `verify-story` command (validated, never commits); use `./govern.py dashboard-edit` for browser controls

---

## 3. Directory Placement Rules
* **Ownership roots**: `.governance` records `engine_dir` for framework code, templates, dashboard source and framework guides separately from `project_docs_dir` for authored project documents and generated views. Fresh installs use `governance` and `docs/governance`; use the recorded paths when customized.
* **Idea Scratchpads**: Local `docs/ideas/IDEA-<workspace>-####-<slug>.md`; shared `docs/ideas/IDEA-####-<slug>.md`.
* **Product Requirements (PRDs)**: Local `docs/product/PRD-<workspace>-####-<slug>.md`; shared `docs/product/PRD-####-<slug>.md`.
* **Backlog, Epics & Stories**: Local `docs/backlog/epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md` and `stories/STORY-<workspace>-####.####-<SLUG>.md`; shared `docs/backlog/epic-####-<slug>/EPIC-####-<SLUG>.md` and `stories/STORY-####.####-<SLUG>.md`.
* **Architecture Specifications**: `docs/architecture/XX-NAME.md`
* **Design Specs**: Local `docs/design-specs/SPEC-<workspace>-####-<slug>.md`; shared `docs/design-specs/SPEC-####-<slug>.md`. UX designs use the corresponding `UX` prefix.
* **Architecture Decision Records**: Local `docs/adr/ADR-<workspace>-####-<slug>.md`; shared `docs/adr/ADR-####-<slug>.md`.
* **Session Handoffs**: Local `docs/history/handoffs/HANDOFF-<workspace>-####-<slug>.md`; shared `HANDOFF-####-<slug>.md`.
* **Pull Request Reports**: Local `docs/history/prs/PR-<workspace>-####-<slug>.md`; shared `PR-####-<slug>.md`.
* **Project design rules**: root `DESIGN.md` (fixed-name singleton)
* **Framework guides**: `<engine_dir>/guides/`; project-specific guides stay under `<project_docs_dir>/user-guides/`.
* 🚫 **PROHIBITIONS**:
  - NEVER place new `.md` files in the repository root (`/`). Root is reserved for `README.md`, `AGENTS.md`, `DESIGN.md`, and build files.
  - NEVER place new `.md` files directly in `docs/` root (except the generated `docs/STATUS.md`).

---

## 4. Status, Commits & Index Rules
* **Story status is the only hand-edited status.** A Story spec's `status:` frontmatter is the one work-status value you edit. Epic status is derived from its Stories. Generated views are never hand-edited; run `./govern.py sync-status`.
* **Human verification steps**: write an app walkthrough using normal in-app navigation, named controls, concrete inputs, and visible expected results. Use a direct URL only for a condition that cannot be reached through app navigation, and explain why. Do not ask the operator to run commands or perform setup, data preparation, or checks the AI agent can do; list only prerequisites the operator must provide. If there is no application interface, say so and give the simplest practical human verification.
* **Closing a Story**: update sections 5 and 6, add `Test plan vs actual`, run `./govern.py set-story-status --story X.Y --status in_review`, then `./govern.py sync-status` and `./govern.py lint-docs`, and stop for operator verification. Only after the operator says they verified that Story may an agent run `./govern.py verify-story --story X.Y --by "<operator name>"`; a pass moves it to `closing`, never to `completed`. Completion requires integration on the effective target and passing integrated checks via `./govern.py complete-story`. A close-out prompt copied and sent by the operator is explicit integration authorization; agents do not ask again. Agents must not merge without explicit operator authorization.
* **Changing governed facts**: use the `./govern.py set-*` commands instead of hand-editing frontmatter, header lines and README rows. They validate, keep files in agreement and never commit. `./govern.py dashboard-edit` offers the same edits as dashboard controls.
* **UI work follows `DESIGN.md`**: when a Story adds or changes a page, screen or component, and `DESIGN.md` exists, read it first, follow it, and link it (and the Story's `design_spec`) from the Story. Record a decision in `DESIGN.md` only when it establishes a reusable, project-wide UI rule that is not already covered; keep feature-specific decisions and rationale in the Story or design spec. Projects with no UI may leave `DESIGN.md` as a stub or not have one.
* **Commit trailer**: every commit for a Story ends with a `Story: X.Y` trailer (comma-separate multiple Stories). Commit lists are derived from `git log`, never pasted into docs. A commit that only creates or edits planning documents still carries the trailer; `./govern.py lint-docs` does not treat it as implementation.
* **Folder indexes**: when you create or modify a document in `docs/<category>/`, its row in that folder's `README.md` is added for you by the `./govern.py new-*` scaffold commands (a stub: improve its Summary); add or update the row yourself when you edit a document or create one by hand.

---

## 5. Lifecycle Phase
Read `lifecycle_phase` from `.governance` before you change a schema, API, file format or persisted data. It says whether anyone depends on today's behavior. Set it with `./govern.py set-lifecycle-phase --phase <phase>`; if it is missing, ask the operator instead of assuming.
* **`pre-release`**: no users and no data worth keeping. Break freely, replace rather than patch, delete the old code in the same change. Add no shims, fallbacks to old behavior, deprecation flags or data migrations.
* **`beta`**: a few known users. Breaking changes are allowed but announced; migrations are cheap and one-shot; no long-lived compatibility layers.
* **`live`**: real users and data. Any change to a persisted or public contract needs backward compatibility, a migration, a deprecation window and a rollback plan.
* **`maintenance`**: as `live`, and prefer fixes over change.
* Legacy handling is not banned in `pre-release`: a Story may carry an explicit, justified exception (for example, migrating the operator's own local data). Say so in your reasoning when you decline to add compatibility code because of the phase.
* Moving the project to `live` is a recorded decision: write an ADR (`./govern.py new-adr`) when the phase changes to `live`.
"""

# `--update` warns when an existing AGENTS.md lacks this marker (see update_governance).
AGENTS_RULES_MARKER = "`Story: X.Y` trailer"
# Also warned about, but only for a project that has a DESIGN.md (see report_release_and_stamp).
DESIGN_RULE_MARKER = "UI work follows `DESIGN.md`"
AGENTS_LIFECYCLE_MARKER = "## 5. Lifecycle Phase"
# The hand-off rule's section 6 line (renamed from "Plan vs actual" in 2026-10-06.2).
AGENTS_TEST_PLAN_MARKER = "Test plan vs actual"

# docs/STATUS.md is generated wholesale by `./govern.py sync-status`; this seed only carries the
# project name (read back from its title) until the first sync replaces it.
STATUS_MD_SEED = "# __PROJECT_NAME__ — Epic & Story Status Tracker\n"

EPIC0_TEMPLATE = """---
id: "EPIC-0"
title: "Walking Skeleton"
type: "epic-plan"
status: "in_progress"
created: "2026-09-27"
updated: "2026-09-27"
surfaces:
  - core
stories_total: 2
stories_done: 1
---

# Epic 0 — Walking Skeleton

> **Status:** 🟨 In Progress
> **Canonical Plan:** this file
> **Master Backlog:** [`docs/STATUS.md`](../../STATUS.md)

## 1. Executive Summary & Goal
Establish the initial walking skeleton, project repository structure, build automation, and documentation governance.

## 2. Architecture Lineage & Invariants
- Minimal zero-dependency baseline.
- Automated verification via `govern.py`.

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| [`Story 0.1`](./stories/STORY-0.1-REPOSITORY-INITIALIZATION.md) | Repository initialization | ✅ Completed | [`STORY-0.1`](./stories/STORY-0.1-REPOSITORY-INITIALIZATION.md) |
| [`Story 0.2`](./stories/STORY-0.2-MIGRATE-EXISTING-DOCUMENTS.md) | Migrate existing documents | 🟦 Planned | [`STORY-0.2`](./stories/STORY-0.2-MIGRATE-EXISTING-DOCUMENTS.md) |

## 4. Verification & Testing Strategy
- Clean governance build and status generation.
"""

STORY0_TEMPLATE = """---
id: STORY-0.1
epic_id: EPIC-0
title: "Repository initialization"
type: story-spec
status: completed
surfaces:
  - core
parent_epic: docs/backlog/epic-0-walking-skeleton/EPIC-0-WALKING-SKELETON.md
---

# Story 0.1 — Repository initialization

> **Parent Epic:** [Walking Skeleton](../EPIC-0-WALKING-SKELETON.md)  
> **Status:** ✅ Completed  
> **Living Tracker:** [`docs/STATUS.md`](../../../STATUS.md)

---

## 1. Executive Summary & User/Operator Benefit
Initialize the __PROJECT_NAME__ codebase with documentation governance, scaffolding tools, and an interactive status dashboard.

---

## 2. Scope & Technical Requirements
- Standard documentation hierarchy established.
- `govern.py` automation for scaffolding and dashboard generation.

---

## 3. Atomic Tasks
- [x] Task 0.1.1: Initialize project directory and git repository.
- [x] Task 0.1.2: Install documentation templates and dashboard generator.
- [x] Task 0.1.3: Generate initial status dashboard.

---

## 4. Acceptance Gates & Verification Evidence
- [x] `./govern.py dashboard` produces `docs/dashboard/status-dashboard.html`.
- [x] Zero drift detected between documents and `docs/STATUS.md`.
"""

STORY0_MIGRATION_TEMPLATE = """---
id: STORY-0.2
epic_id: EPIC-0
title: "Migrate existing documents"
type: story-spec
status: planned
surfaces:
  - core
parent_epic: docs/backlog/epic-0-walking-skeleton/EPIC-0-WALKING-SKELETON.md
---

# Story 0.2 — Migrate existing documents

> **Parent Epic:** [Walking Skeleton](../EPIC-0-WALKING-SKELETON.md)  
> **Status:** 🟦 Planned  
> **Living Tracker:** [`docs/STATUS.md`](../../../STATUS.md)  
> **Migration Playbook:** [`DOCUMENTATION-MIGRATION-PROMPTS.md`](../../../user-guides/DOCUMENTATION-MIGRATION-PROMPTS.md)

---

## 1. Executive Summary & User/Operator Benefit
Bring any documentation that existed before governance was installed (scattered `docs/`, `notes/`, `wiki/`, `spec/`, or root-level `.md` files) into the canonical Epic → Story → Task structure with zero information loss. If the project has no legacy documentation, mark this story completed as not applicable.

---

## 2. Scope & Technical Requirements
- Inventory existing documentation and choose a strategy from the playbook: **Prompt A** (one-shot, fewer than ~30 files) or **Prompts B.1 → B.4** (phased, larger repos).
- Hand the chosen prompt from [`DOCUMENTATION-MIGRATION-PROMPTS.md`](../../../user-guides/DOCUMENTATION-MIGRATION-PROMPTS.md) to an AI coding assistant.
- Migrated documents land in the standard `docs/` categories with YAML frontmatter and scoped `README.md` index rows.

---

## 3. Atomic Tasks
- [ ] Task 0.2.1: Inventory legacy documents and choose the migration strategy.
- [ ] Task 0.2.2: Run the migration prompt(s) from the playbook.
- [ ] Task 0.2.3: Review migrated docs for zero information loss; remove or archive originals.
- [ ] Task 0.2.4: Run `./govern.py sync-status`, `./govern.py lint-docs`, and `./govern.py dashboard`.

---

## 4. Acceptance Gates & AI Self-Audit
- [ ] Every legacy document is migrated, archived, or explicitly recorded as out of scope.
- [ ] `./govern.py lint-docs` reports zero drift.
- [ ] `docs/STATUS.md` and `docs/dashboard/status-dashboard.html` reflect the migrated Epics and Stories.

---

## 5. Human Verification Procedure (Step-by-Step)
1. Open `docs/dashboard/status-dashboard.html` and confirm the migrated Epics appear.
2. Spot-check three migrated documents against their originals for lost content.
"""

README_STATUS_SNIPPET = """## 🚦 Roadmap & Living Status

- 📊 **Interactive Roadmap Dashboard**: [`__PROJECT_DOCS__/dashboard/status-dashboard.html`](__PROJECT_DOCS__/dashboard/status-dashboard.html) *(Open locally in your browser)*
- 📋 **Living Progress Tracker**: [`__PROJECT_DOCS__/STATUS.md`](__PROJECT_DOCS__/STATUS.md)
- 🤖 **AI Coding Assistant Guidelines**: [`AGENTS.md`](AGENTS.md)
- 📝 **Governance Engine Templates**: [`__ENGINE_TEMPLATES__/`](__ENGINE_TEMPLATES__/)
"""

DOCS_ROOT_README_TEMPLATE = """# __PROJECT_NAME__ — Documentation Map & Master Hub

> **Quick Links:**
> - Living Roadmap Status & Checklist: [`STATUS.md`](./STATUS.md)
> - Interactive Visual Dashboard: [`status-dashboard.html`](./dashboard/status-dashboard.html)
> - AI Assistant Operating Guide: [`../AGENTS.md`](../AGENTS.md)
> - Fresh Install & Project Startup: [`user-guides/FRESH-INSTALL-STARTUP-GUIDE.md`](./user-guides/FRESH-INSTALL-STARTUP-GUIDE.md)
> - Starter Engineering Templates: [`__ENGINE_TEMPLATES__/`](__ENGINE_TEMPLATES__/)

---

## 📁 Documentation Taxonomy & Category Indices

To maintain clarity and prevent merge contention across parallel AI coding sessions, the __PROJECT_NAME__ documentation tree is organized into dedicated categorical directories, each maintaining its own scoped index:

| Directory | Index | Scope & Purpose | Document Lifecycle |
|---|---|---|---|
| [`ideas/`](ideas/) | [`ideas/README.md`](ideas/README.md) | **Idea Scratchpad & Early Explorations**<br>Back-of-napkin concepts, rough sketches, and open questions not yet ready for PRDs or Epics. | **Idea Scratchpad**<br>Draft, exploring, graduated, parked, or discarded |
| [`product/`](product/) | [`product/README.md`](product/README.md) | **Product Requirements & Strategy**<br>PRDs, MVP specifications, persona definitions, and business requirements. | **Living Product Specs**<br>Feature requirements & scope gates |
| [`backlog/`](backlog/) | [`backlog/README.md`](backlog/README.md) | **Epic Execution Plans & Backlog Stories**<br>Delivery sequence, platform capabilities, and machine-readable Story specifications. | **Backlog**<br>Active goals and epic execution plans |
| [`architecture/`](architecture/) | [`architecture/README.md`](architecture/README.md) | **Core Living Specifications**<br>System topology, data models, protocols, and security boundaries. | **Living**<br>Updated as code and architecture evolve |
| [`design-specs/`](design-specs/) | [`design-specs/README.md`](design-specs/README.md) | **Feature Design Specifications**<br>UX interaction flows, deep technical walkthroughs, UI layout plans, and component specs. | **Design Spec**<br>Feature and subsystem reference |
| [`adr/`](adr/) | [`adr/README.md`](adr/README.md) | **Architecture Decision Records**<br>Formal log of technical choices, design trade-offs, and architectural invariants. | **Immutable ADR**<br>Append-only decision log |
| [`history/`](history/) | [`history/README.md`](history/README.md) | **Historical Archives & Handoffs**<br>Milestone handoffs, canary test evidence, completion audits, and operator runbooks. | **Archived**<br>Read-only milestone records |
| [`user-guides/`](user-guides/) | [`user-guides/README.md`](user-guides/README.md) | **User & Developer Guides**<br>Task-oriented operational guides for operators and engineers. | **Living**<br>Matches current production behavior |
| [`Engine templates`](__ENGINE_TEMPLATES__) | [`Template index`](__ENGINE_TEMPLATES__README.md) | **Starter Engineering Templates**<br>Canonical templates for PRDs, Epics, Stories, ADRs, Design Specs, and Handoffs. | **Living Standards**<br>Starter templates for new docs |

---

## 🧭 Navigation & AI Contributor Protocol

All AI coding assistants contributing to __PROJECT_NAME__ must adhere to the folder-level index governance in [`../AGENTS.md`](../AGENTS.md):
* **Placement**: Place new documents inside their appropriate categorical directory (`ideas/`, `product/`, `backlog/`, `architecture/`, `design-specs/`, `adr/`, `history/`, or `user-guides/`).
* **Registration**: When creating or updating a document, update the corresponding `README.md` index inside that specific directory.
* **Prohibition**: Never place new standalone documentation files in the repository root or directly in `docs/` (except the generated `STATUS.md`).
"""

IDEAS_README_TEMPLATE = """# Idea Scratchpad & Early Explorations (`docs/ideas/`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Governance Standard:** [`__ENGINE_GUIDES__/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md`](__ENGINE_GUIDES__/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md)  
> **Status Policy:** **Idea Scratchpad** (Lightweight back-of-napkin concepts prior to PRD or Epic decomposition)

This directory captures early-stage ideas, rough sketches, and exploratory notes that are not yet ready for formal Product Requirements Documents (PRDs) or Epics and Stories.

---

## 💡 Recorded Ideas

| Document | Title | Summary | Status |
|---|---|---|---|
| *(No Ideas recorded yet. Scaffold your first with `./govern.py new-idea --slug name --title "Idea Title"`)* | | | |
"""

PRODUCT_README_TEMPLATE = """# Product Requirements & Strategy Specifications (`docs/product/`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Governance Standard:** [`../architecture/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md`](../architecture/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md)  
> **Status Policy:** **Living Product Specs** (Product Requirements Documents, MVP specifications, and user journey definitions)

This directory houses Product Requirements Documents (PRDs), MVP specifications, user journey maps, and business goals governing the platform. Each PRD defines the problem statement, persona workflows, prioritized requirements (P0/P1/P2), and explicit non-goals before work is decomposed into Epics and Stories in `docs/backlog/`.

---

## 🎯 Product Specifications

| Document | Type | Summary | Target Epic | Status |
|---|---|---|---|---|
| *(No PRDs recorded yet. Scaffold your first with `./govern.py new-prd --slug name --title "Feature Name"`)* | | | | |
"""

BACKLOG_README_TEMPLATE = """# Master Backlog & Epic Execution Plans (`docs/backlog/`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Living Status Dashboard:** [`../STATUS.md`](../STATUS.md)  
> **Status Policy:** **Backlog** (Structured Epic blueprints and standalone Story specifications)

The delivery plan is configured in [`releases.json`](./releases.json), with Story `release:` assignments and Epic `horizon:` values. `ROADMAP.md` is generated by `./govern.py sync-status`; use `./govern.py set-release` and `./govern.py set-release-settings` to edit release definitions and branch targets.

This directory organizes all project initiatives into dedicated workspace-namespaced Epic directories. Each contains its primary execution plan (`EPIC-<workspace>-####-<SLUG>.md`) and a `stories/` directory containing machine-readable Story specifications (`STORY-<workspace>-####.####-<SLUG>.md`).

---

## 📦 Project Epics & Story Specifications

| Epic Directory | Title | Story Count | Story Specifications | Status |
|---|---|---|---|---|
__BACKLOG_EPIC_ROWS__
"""

ARCHITECTURE_README_TEMPLATE = """# Core Architecture Specifications (`docs/architecture/`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Status Policy:** **Living** (Must be maintained and updated as code and contracts evolve)

This directory contains foundational technical specifications, system invariants, security boundaries, and protocol contracts governing __PROJECT_NAME__.

---

## 📚 Architecture Documents

| Document | Summary | Status |
|---|---|---|
| [`15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md`](./15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md) | Documentation, backlog & planning governance: Epic/Story/Task taxonomy, architecture lineage, YAML frontmatter & maintenance cadence | Living |
"""

DESIGN_SPECS_README_TEMPLATE = """# Feature Design Specs & Technical Walkthroughs (`docs/design-specs/`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Status Policy:** **Design Spec** (Living feature specifications and technical walkthroughs)

This directory contains feature specifications, UX interaction designs, technical walkthroughs, and UI layout plans.

---

## 🎨 Feature Design Specifications

| Document | Category | Summary | Related Epic |
|---|---|---|---|
| *(No design specs yet. Scaffold your first with `./govern.py new-design-spec --slug name --title "Feature Name"`)* | | | |
"""

ADR_README_TEMPLATE = """# Architecture Decision Records (`docs/adr/`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Status Policy:** **Immutable ADR** (Append-only historical record of foundational technical decisions)

This directory contains the formal log of fundamental architecture decisions, design trade-offs, and invariants.

---

## 🏛️ Architecture Decision Log

| Number | Document | Decision Summary | Status |
|---|---|---|---|
| *(No ADRs recorded yet. Scaffold your first with `./govern.py new-adr --slug decision-title --title "Decision Title"`)* | | | |
"""

HISTORY_README_TEMPLATE = """# Historical Archives & Handoffs (`docs/history/`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Status Policy:** **Archived** (Read-only historical snapshots, handoff records, canary audits, and operator runbooks)

This directory preserves epic transition handoffs, evidence runs, completion audits, and operator runbooks across development milestones.

---

## 📦 Implementation Handoffs (`handoffs/`)

| Document | Epic / Scope | Summary |
|---|---|---|
| *(No handoffs archived yet. Scaffold one with `./govern.py new-handoff --epic-id 1`)* | | |

## 📄 PR Completion Reports (`prs/`)

| Document | Epic / Scope | Summary |
|---|---|---|
| *(No PR reports recorded yet. Scaffold one with `./govern.py new-pr --slug delivery --title "Delivery report"`)* | | |
"""

USER_GUIDES_README_TEMPLATE = """# User & Developer Guides (`engine/guides/`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Status Policy:** **Living** (Must match current application capabilities and developer workflows)

This directory contains task-oriented operational guides, workflows, and walkthroughs for users, developers, and operators.

---

## 📖 Available Guides

| Guide | Audience / Domain | Summary |
|---|---|---|
| [`STATUS-DASHBOARD.md`](./STATUS-DASHBOARD.md) | AI Agents, Developers & Operators | Interactive visual roadmap dashboard generator, zero-drift synchronization, and CLI reference |
| [`FRESH-INSTALL-STARTUP-GUIDE.md`](./FRESH-INSTALL-STARTUP-GUIDE.md) | Project Operators & AI Agents | Git setup, governance bootstrap, Phase 0 planning prompts, document refinement, and client-informed design setup |
| [`GOVERN-COMMANDS.md`](./GOVERN-COMMANDS.md) | AI Agents, Architects & Developers | Complete `govern.py` reference for scaffolding, editing, anti-drift, dashboards, updates, tests, and packaging |
| [`DOCUMENTATION-RECONCILIATION-RUNBOOK.md`](./DOCUMENTATION-RECONCILIATION-RUNBOOK.md) | AI Agents & Developers | Template reconciliation and drift-repair runbook |
| [`DOCUMENTATION-MIGRATION-PROMPTS.md`](./DOCUMENTATION-MIGRATION-PROMPTS.md) | AI Agents | Prompts for migrating a legacy project's docs into governance |
| [`GOVERNANCE-RELEASE-NOTES.md`](./GOVERNANCE-RELEASE-NOTES.md) | AI Agents & Engineers | What each governance release changed and what your project must do after `./govern.py update-governance` |
"""


def analyze_project(
    target: Path,
    project_name: str,
    init_epic0: bool,
    update_readme: bool = True,
) -> None:
    target = target.resolve()
    print("\n" + "=" * 80)
    print("  \033[1;36mAgent OS Documentation & Planning Governance — Impact Analysis (Dry Run)\033[0m")
    print("=" * 80)
    print(f"  Target Repository: \033[1m{target}\033[0m")
    print(f"  Project Title:     \033[1m{project_name}\033[0m")
    print(f"  Starter Epic 0:    {'Scaffold Walking Skeleton' if init_epic0 else 'Omit (--no-epic0)'}")
    print(f"  Root README Links: {'Update with status section' if update_readme else 'Omit (--no-readme)'}")
    print("=" * 80 + "\n")

    if not target.exists():
        print("  \033[1;33m[!] Target directory does not exist yet. It will be initialized as a new folder.\033[0m\n")

    # 1. Directories
    print("\033[1;34m📁 1. Directory Structure Plan:\033[0m")
    dirs = [
        "docs/ideas",
        "docs/product",
        "engine/templates",
        "docs/backlog",
        "docs/architecture",
        "docs/design-specs",
        "docs/adr",
        "docs/history/handoffs",
        "docs/history/prs",
        "engine/guides",
        "engine/dashboard",
        "engine/scripts",
    ]
    for d in dirs:
        dp = GovernancePaths.load(target).destination(d)
        if dp.exists():
            print(f"   \033[0;32m✓\033[0m {d}/ (already exists)")
        else:
            print(f"   \033[1;32m+\033[0m {d}/ (will be created)")

    # 2. Files to be Created (New)
    print("\n\033[1;34m📄 2. Files to be CREATED (New):\033[0m")
    created_count = 0

    govern_cli = target / "govern.py"
    if not govern_cli.exists():
        print("   \033[1;32m+\033[0m govern.py (Python 3 CLI for scaffolding, editing, sync, lint, and dashboard commands)")
        created_count += 1

    print("   \033[1;32m+\033[0m scripts/generate_status_dashboard.py (Status synchronizer & dashboard generator)")
    print("   \033[1;32m+\033[0m engine/scripts/reconcile_docs.py (Template reconciler & drift linter)")
    print("   \033[1;32m+\033[0m scripts/governance_edit.py + scripts/dashboard_server.py (govern.py edit commands and dashboard-edit)")
    print("   \033[1;32m+\033[0m scripts/governance_stamp.py + .governance (Release stamp: name, version, update source)")
    print("   \033[1;32m+\033[0m engine/dashboard/status-dashboard.template.html (Customized dashboard HTML template)")
    print("   \033[1;32m+\033[0m docs/dashboard/status-dashboard.html (Zero-dependency visual dashboard compiled from disk)")
    created_count += 5

    dash_guide = GovernancePaths.load(target).engine / "guides" / "STATUS-DASHBOARD.md"
    if not dash_guide.exists():
        print("   \033[1;32m+\033[0m engine/guides/STATUS-DASHBOARD.md (Status dashboard user guide & CLI reference)")
        created_count += 1

    command_guide = GovernancePaths.load(target).engine / "guides" / "GOVERN-COMMANDS.md"
    if not command_guide.exists():
        print("   \033[1;32m+\033[0m engine/guides/GOVERN-COMMANDS.md (govern.py command reference guide)")
        created_count += 1

    startup_guide = GovernancePaths.load(target).engine / "guides" / "FRESH-INSTALL-STARTUP-GUIDE.md"
    if not startup_guide.exists():
        print("   \033[1;32m+\033[0m engine/guides/FRESH-INSTALL-STARTUP-GUIDE.md (Fresh install and project startup walkthrough)")
        created_count += 1

    reconcile_guide = GovernancePaths.load(target).engine / "guides" / "DOCUMENTATION-RECONCILIATION-RUNBOOK.md"
    if not reconcile_guide.exists():
        print("   \033[1;32m+\033[0m engine/guides/DOCUMENTATION-RECONCILIATION-RUNBOOK.md (Template reconciliation runbook)")
        created_count += 1

    migration_prompts_guide = GovernancePaths.load(target).engine / "guides" / "DOCUMENTATION-MIGRATION-PROMPTS.md"
    if not migration_prompts_guide.exists():
        print("   \033[1;32m+\033[0m engine/guides/DOCUMENTATION-MIGRATION-PROMPTS.md (AI-agent prompts for migrating legacy docs into governance)")
        created_count += 1



    governance_standard = GovernancePaths.load(target).engine / "guides" / "15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md"
    if not governance_standard.exists():
        print("   \033[1;32m+\033[0m engine/guides/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md (Governance Standard linked from templates and guides)")
        created_count += 1

    status_md = GovernancePaths.load(target).docs / "STATUS.md"
    if not status_md.exists():
        print("   \033[1;32m+\033[0m docs/STATUS.md (Generated status view, written by the initial sync)")
        created_count += 1

    templates = [
        "engine/templates/IDEA-TEMPLATE.md",
        "engine/templates/PRD-TEMPLATE.md",
        "engine/templates/EPIC-TEMPLATE.md",
        "engine/templates/STORY-TEMPLATE.md",
        "engine/templates/ADR-TEMPLATE.md",
        "engine/templates/DESIGN-SPEC-TEMPLATE.md",
        "engine/templates/HANDOFF-TEMPLATE.md",
        "engine/templates/PR-TEMPLATE.md",
        "engine/templates/README.md",
    ]
    for t in templates:
        tp = target / t
        if not tp.exists():
            print(f"   \033[1;32m+\033[0m {t}")
            created_count += 1

    indices = [
        "docs/README.md",
        "docs/ideas/README.md",
        "docs/product/README.md",
        "docs/backlog/README.md",
        "docs/architecture/README.md",
        "docs/design-specs/README.md",
        "docs/adr/README.md",
        "docs/history/README.md",
        "engine/guides/README.md",
    ]
    for idx in indices:
        ip = target / idx
        if not ip.exists():
            print(f"   \033[1;32m+\033[0m {idx} (Category index table)")
            created_count += 1

    if init_epic0:
        print("   + docs/backlog/epic-<workspace>-0000-walking-skeleton/EPIC-<workspace>-0000-WALKING-SKELETON.md")
        print("   + docs/backlog/epic-<workspace>-0000-walking-skeleton/stories/STORY-<workspace>-0000.0001-REPOSITORY-INITIALIZATION.md")
        print("   + docs/backlog/epic-<workspace>-0000-walking-skeleton/stories/STORY-<workspace>-0000.0002-MIGRATE-EXISTING-DOCUMENTS.md")
        created_count += 3

    # 3. Files to be Modified
    print("\n\033[1;34m✏️  3. Files to be MODIFIED (Non-destructive appends):\033[0m")
    modified_count = 0

    if (target / "Makefile").exists():
        print("   \033[0;32m✓\033[0m Makefile (project-owned; left untouched)")

    agents_md = target / "AGENTS.md"
    if agents_md.exists():
        ag_content = agents_md.read_text(encoding="utf-8")
        line_count = len(ag_content.splitlines())
        if "Work Breakdown Taxonomy" not in ag_content:
            print(f"   \033[1;33m~\033[0m AGENTS.md (Preserves {line_count} existing lines; appends AI governance rules to bottom)")
            modified_count += 1
        else:
            print("   \033[0;32m✓\033[0m AGENTS.md (Already contains governance rules; no changes)")
    else:
        print("   \033[1;32m+\033[0m AGENTS.md (New AI coding assistant governance guide)")
        created_count += 1

    if update_readme:
        readme_md = target / "README.md"
        if readme_md.exists():
            rm_content = readme_md.read_text(encoding="utf-8")
            if "status-dashboard.html" not in rm_content and "STATUS.md" not in rm_content:
                print("   \033[1;33m~\033[0m README.md (Preserves existing content; appends Roadmap & Living Status links)")
                modified_count += 1
            else:
                print("   \033[0;32m✓\033[0m README.md (Already references status dashboard; no changes)")
        else:
            print("   \033[1;32m+\033[0m README.md (New project overview with Roadmap & Living Status links)")
            created_count += 1
    else:
        print("   \033[0;37m-\033[0m README.md (Skipped via --no-readme)")

    # 4. Existing Content Preserved
    print("\n\033[1;34m🛡️  4. Existing Content That Will Remain Untouched:\033[0m")
    prod_dir = GovernancePaths.load(target).docs / "product"
    if prod_dir.exists():
        existing_prods = [f.name for f in prod_dir.glob("*.md") if f.name != "README.md"]
        if existing_prods:
            print(f"   \033[0;32m✓\033[0m {len(existing_prods)} existing product spec(s) in docs/product/ ({', '.join(existing_prods[:3])}{'...' if len(existing_prods) > 3 else ''})")

    adr_dir = GovernancePaths.load(target).docs / "adr"
    if adr_dir.exists():
        existing_adrs = [f.name for f in adr_dir.glob("*.md") if f.name != "README.md"]
        if existing_adrs:
            print(f"   \033[0;32m✓\033[0m {len(existing_adrs)} existing ADR(s) in docs/adr/ ({', '.join(existing_adrs[:3])}{'...' if len(existing_adrs) > 3 else ''})")

    arch_dir = GovernancePaths.load(target).docs / "architecture"
    if arch_dir.exists():
        existing_arch = [f.name for f in arch_dir.glob("*.md") if f.name != "README.md"]
        if existing_arch:
            print(f"   \033[0;32m✓\033[0m {len(existing_arch)} existing architecture spec(s) in docs/architecture/ ({', '.join(existing_arch[:3])})")

    docs_dir = GovernancePaths.load(target).docs
    if docs_dir.exists():
        standard_subdirs = {"templates", "ideas", "product", "backlog", "architecture", "design-specs", "adr", "history", "user-guides"}
        custom_subdirs = [d.name for d in docs_dir.iterdir() if d.is_dir() and d.name not in standard_subdirs]
        if custom_subdirs:
            print(f"   \033[0;32m✓\033[0m {len(custom_subdirs)} existing custom doc folder(s) ({', '.join(custom_subdirs[:4])}{'...' if len(custom_subdirs) > 4 else ''})")

    print("   \033[0;32m✓\033[0m All application source code, package configurations, tests, and database models")

    print("\n" + "=" * 80)
    print(f"  \033[1;32mAnalysis Complete:\033[0m {created_count} file(s) to create, {modified_count} file(s) to safely append.")
    print("  \033[1;33mNo files were modified. This was a dry-run analysis.\033[0m")
    print("  To apply these changes, run the command without --analyze (or without --dry-run).")
    print("=" * 80 + "\n")


def bootstrap_project(
    target: Path,
    project_name: str,
    init_epic0: bool,
    update_readme: bool = True,
    create_design: bool = False,
) -> None:
    target = target.resolve()
    target.mkdir(parents=True, exist_ok=True)
    print_step(f"Bootstrapping documentation governance into: {target}")
    print_info(f"Project Name: {project_name}")

    # 1. Scaffolding directories
    dirs = [
        "docs/ideas",
        "docs/product",
        "engine/templates",
        "docs/backlog",
        "docs/architecture",
        "docs/design-specs",
        "docs/adr",
        "docs/history/handoffs",
        "engine/guides",
        "engine/dashboard",
        "engine/scripts",
    ]
    for d in dirs:
        (GovernancePaths.load(target).destination(d)).mkdir(parents=True, exist_ok=True)
    print_step(f"Created project documentation directories in {GovernancePaths.load(target).docs.relative_to(target)}/")

    # 1b. Category Index READMEs
    workspace_id = get_or_create_workspace_id(target) if init_epic0 else None
    epic0_dir_name = f"epic-{workspace_id}-0000-walking-skeleton" if workspace_id else ""
    epic0_file_name = f"EPIC-{workspace_id}-0000-WALKING-SKELETON.md" if workspace_id else ""
    epic0_row = (
        f"| [`{epic0_dir_name}`](./{epic0_dir_name}/{epic0_file_name}) | **Walking Skeleton** | 2 stories | [`stories/`](./{epic0_dir_name}/stories/) | 🟨 In Progress |"
        if init_epic0
        else "| *(No Epics created yet. Scaffold your first with `./govern.py new-epic --slug core --title \"Core Feature\"`)* | | | | |"
    )

    indices = [
        ("docs/README.md", DOCS_ROOT_README_TEMPLATE),
        ("docs/ideas/README.md", IDEAS_README_TEMPLATE),
        ("docs/product/README.md", PRODUCT_README_TEMPLATE),
        ("docs/backlog/README.md", BACKLOG_README_TEMPLATE.replace("__BACKLOG_EPIC_ROWS__", epic0_row)),
        ("docs/architecture/README.md", ARCHITECTURE_README_TEMPLATE),
        ("docs/design-specs/README.md", DESIGN_SPECS_README_TEMPLATE),
        ("docs/adr/README.md", ADR_README_TEMPLATE),
        ("docs/history/README.md", HISTORY_README_TEMPLATE),
        ("engine/guides/README.md", USER_GUIDES_README_TEMPLATE),
    ]

    for rel_path, tmpl in indices:
        idx_path = GovernancePaths.load(target).destination(rel_path)
        if not idx_path.exists():
            paths = GovernancePaths.load(target)
            engine_templates = os.path.relpath(paths.templates, idx_path.parent).replace(os.sep, "/")
            engine_guides = os.path.relpath(paths.engine / "guides", idx_path.parent).replace(os.sep, "/")
            docs_rel = paths.docs.relative_to(target).as_posix()
            rendered = (
                tmpl.replace("__PROJECT_NAME__", project_name)
                .replace("__ENGINE_TEMPLATES__", engine_templates)
                .replace("__ENGINE_GUIDES__", engine_guides)
                .replace("docs/ideas/", docs_rel + "/ideas/")
            )
            rendered = rendered.replace("__ENGINE_TEMPLATES__README.md", engine_templates + "/README.md")
            idx_path.write_text(rendered, encoding="utf-8")
            print_step(f"Created category index {idx_path.relative_to(target)}")
        else:
            print_info(f"{rel_path} already exists (preserving).")

    # 2. Copy templates
    templates = [
        "IDEA-TEMPLATE.md",
        "PRD-TEMPLATE.md",
        "EPIC-TEMPLATE.md",
        "STORY-TEMPLATE.md",
        "ADR-TEMPLATE.md",
        "DESIGN-SPEC-TEMPLATE.md",
        "DESIGN-TEMPLATE.md",
        "HANDOFF-TEMPLATE.md",
        "PR-TEMPLATE.md",
        "README.md",
    ]
    for t in templates:
        src = GovernancePaths.load(SOURCE_ROOT).templates / t
        dst = GovernancePaths.load(target).templates / t
        if src.exists():
            shutil.copy2(src, dst)
    print_step(f"Copied canonical starter templates to {GovernancePaths.load(target).templates.relative_to(target)}/")

    # 3. Copy dashboard tools and governance engines
    dash_script = GovernancePaths.load(SOURCE_ROOT).scripts / "generate_status_dashboard.py"
    shutil.copy2(dash_script, GovernancePaths.load(target).scripts / "generate_status_dashboard.py")
    (GovernancePaths.load(target).scripts / "generate_status_dashboard.py").chmod(0o755)

    reconcile_script = GovernancePaths.load(SOURCE_ROOT).scripts / "reconcile_docs.py"
    if reconcile_script.exists():
        shutil.copy2(reconcile_script, GovernancePaths.load(target).scripts / "reconcile_docs.py")
        (GovernancePaths.load(target).scripts / "reconcile_docs.py").chmod(0o755)

    stamp_script = GovernancePaths.load(SOURCE_ROOT).scripts / "governance_stamp.py"
    shutil.copy2(stamp_script, GovernancePaths.load(target).scripts / "governance_stamp.py")

    for edit_script_name in ("bootstrap_governance.py", "governance_edit.py", "dashboard_server.py", "governance_paths.py", "migrate_directories.py", "migrate_document_ids.py", "workspace_ids.py", "document_ids.py", "document_identity.py", "document_resolution.py"):
        edit_script = GovernancePaths.load(SOURCE_ROOT).scripts / edit_script_name
        if edit_script.exists():
            shutil.copy2(edit_script, GovernancePaths.load(target).scripts / edit_script_name)

    govern_src = SOURCE_ROOT / "govern.py"
    govern_dst = target / "govern.py"
    shutil.copy2(govern_src, govern_dst)
    if os.name != "nt":
        govern_dst.chmod(govern_dst.stat().st_mode | 0o111)

    release_notes_src = GovernancePaths.load(SOURCE_ROOT).destination(stamp_lib.RELEASE_NOTES_PATH)
    if release_notes_src.exists():
        release_notes_dst = GovernancePaths.load(target).destination(stamp_lib.RELEASE_NOTES_PATH)
        release_notes_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(release_notes_src, release_notes_dst)

    dash_template_src = GovernancePaths.load(SOURCE_ROOT).engine / "dashboard" / "status-dashboard.template.html"
    dash_html_content = dash_template_src.read_text(encoding="utf-8")
    dash_html_content = dash_html_content.replace(
        "<title>Agent OS — Status Dashboard</title>",
        f"<title>{project_name} — Status Dashboard</title>",
    ).replace(
        "<h1>Agent OS</h1>",
        f"<h1>{project_name}</h1>",
    )
    (GovernancePaths.load(target).engine / "dashboard").mkdir(parents=True, exist_ok=True)
    (GovernancePaths.load(target).engine / "dashboard" / "status-dashboard.template.html").write_text(
        dash_html_content, encoding="utf-8"
    )

    dash_guide_src = GovernancePaths.load(SOURCE_ROOT).engine / "guides" / "STATUS-DASHBOARD.md"
    if dash_guide_src.exists():
        dash_guide_dst = GovernancePaths.load(target).engine / "guides" / "STATUS-DASHBOARD.md"
        dash_guide_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(dash_guide_src, dash_guide_dst)

    govern_guide_src = GovernancePaths.load(SOURCE_ROOT).engine / "guides" / "GOVERN-COMMANDS.md"
    if govern_guide_src.exists():
        govern_guide_dst = GovernancePaths.load(target).engine / "guides" / "GOVERN-COMMANDS.md"
        govern_guide_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(govern_guide_src, govern_guide_dst)

    startup_guide_src = GovernancePaths.load(SOURCE_ROOT).engine / "guides" / "FRESH-INSTALL-STARTUP-GUIDE.md"
    if startup_guide_src.exists():
        startup_guide_dst = GovernancePaths.load(target).engine / "guides" / "FRESH-INSTALL-STARTUP-GUIDE.md"
        startup_guide_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(startup_guide_src, startup_guide_dst)
        seed_index_rows(target)

    reconcile_guide_src = GovernancePaths.load(SOURCE_ROOT).engine / "guides" / "DOCUMENTATION-RECONCILIATION-RUNBOOK.md"
    if reconcile_guide_src.exists():
        reconcile_guide_dst = GovernancePaths.load(target).engine / "guides" / "DOCUMENTATION-RECONCILIATION-RUNBOOK.md"
        reconcile_guide_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(reconcile_guide_src, reconcile_guide_dst)

    migration_prompts_guide_src = GovernancePaths.load(SOURCE_ROOT).engine / "guides" / "DOCUMENTATION-MIGRATION-PROMPTS.md"
    if migration_prompts_guide_src.exists():
        migration_prompts_guide_dst = GovernancePaths.load(target).engine / "guides" / "DOCUMENTATION-MIGRATION-PROMPTS.md"
        migration_prompts_guide_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(migration_prompts_guide_src, migration_prompts_guide_dst)

    governance_standard_src = GovernancePaths.load(SOURCE_ROOT).engine / "guides" / "15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md"
    if governance_standard_src.exists():
        governance_standard_dst = GovernancePaths.load(target).engine / "guides" / "15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md"
        governance_standard_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(governance_standard_src, governance_standard_dst)

    print_step(f"Installed governance engine under {GovernancePaths.load(target).engine.relative_to(target)} and project documents under {GovernancePaths.load(target).docs.relative_to(target)}")

    # 4. The root Python CLI is the only governance command surface. Existing
    # project Makefiles are project-owned and intentionally left untouched.
    print_step("Installed govern.py command line")

    # 5. AGENTS.md setup
    agents_path = target / "AGENTS.md"
    agents_snippet = AGENTS_SNIPPET_TEMPLATE.replace("__PROJECT_NAME__", project_name)
    paths = GovernancePaths.load(target)
    agents_snippet = agents_snippet.replace("docs/templates/", paths.templates.relative_to(target).as_posix() + "/")
    agents_snippet = agents_snippet.replace("docs/", paths.docs.relative_to(target).as_posix() + "/")
    agents_snippet = agents_snippet.replace("scripts/", paths.scripts.relative_to(target).as_posix() + "/")
    if not agents_path.exists():
        agents_path.write_text(agents_snippet, encoding="utf-8")
        print_step("Created AGENTS.md with documentation governance instructions")
    else:
        existing_agents = agents_path.read_text(encoding="utf-8")
        if "Work Breakdown Taxonomy" not in existing_agents:
            agents_path.write_text(
                existing_agents.rstrip() + "\n\n" + agents_snippet,
                encoding="utf-8",
            )
            print_step("Appended documentation governance rules to existing AGENTS.md")

    # 5b. DESIGN.md (project-owned; created only on request and never overwritten)
    design_path = target / "DESIGN.md"
    if design_path.exists():
        print_info("DESIGN.md already exists (preserving).")
    elif create_design:
        shutil.copy2(GovernancePaths.load(target).templates / "DESIGN-TEMPLATE.md", design_path)
        print_step("Created DESIGN.md from the design template (fill in your layout rules)")
    else:
        print_info("No DESIGN.md. If this project has a UI, run `./govern.py new-design` (or re-run with --design).")

    paths = GovernancePaths.load(target)
    readme_snippet = (README_STATUS_SNIPPET
                      .replace("__PROJECT_DOCS__", quote(paths.docs.relative_to(target).as_posix()))
                      .replace("__ENGINE_TEMPLATES__", quote(paths.templates.relative_to(target).as_posix())))

    # 6. README.md setup (link to dashboard & status)
    if update_readme:
        readme_path = target / "README.md"
        if not readme_path.exists():
            initial_readme = f"# {project_name}\n\n{readme_snippet}\n"
            readme_path.write_text(initial_readme, encoding="utf-8")
            print_step("Created README.md with Roadmap & Living Status links")
        else:
            existing_readme = readme_path.read_text(encoding="utf-8")
            if "status-dashboard.html" not in existing_readme and "STATUS.md" not in existing_readme:
                readme_path.write_text(
                    existing_readme.rstrip() + "\n\n---\n\n" + readme_snippet + "\n",
                    encoding="utf-8",
                )
                print_step("Appended Roadmap & Living Status links to existing README.md")
            else:
                print_info("README.md already references status-dashboard or STATUS.md.")

    # 7. Starter Epic 0 (optional)
    if init_epic0:
        epic0_dir = GovernancePaths.load(target).docs / "backlog" / epic0_dir_name
        stories_dir = epic0_dir / "stories"
        stories_dir.mkdir(parents=True, exist_ok=True)

        epic0_file = epic0_dir / epic0_file_name
        if not epic0_file.exists():
            epic0_text = EPIC0_TEMPLATE.replace("EPIC-0-WALKING-SKELETON.md", epic0_file_name)
            epic0_text = epic0_text.replace("epic-0-walking-skeleton", epic0_dir_name)
            epic0_text = epic0_text.replace("EPIC-0", f"EPIC-{workspace_id}-0000")
            epic0_text = epic0_text.replace("STORY-0.1", f"STORY-{workspace_id}-0000.0001")
            epic0_text = epic0_text.replace("STORY-0.2", f"STORY-{workspace_id}-0000.0002")
            epic0_text = re.sub(r"(?m)^(id: .*)$", rf'\1\norigin_workspace_id: "{workspace_id}"', epic0_text, count=1)
            epic0_file.write_text(epic0_text, encoding="utf-8")

        story0_name = f"STORY-{workspace_id}-0000.0001-REPOSITORY-INITIALIZATION.md"
        story0_file = stories_dir / story0_name
        if not story0_file.exists():
            story0_text = STORY0_TEMPLATE.replace("__PROJECT_NAME__", project_name)
            story0_text = story0_text.replace("STORY-0.1", f"STORY-{workspace_id}-0000.0001").replace("EPIC-0", f"EPIC-{workspace_id}-0000")
            story0_text = story0_text.replace("epic-0-walking-skeleton/EPIC-0-WALKING-SKELETON.md", f"{epic0_dir_name}/{epic0_file_name}")
            story0_text = story0_text.replace("../EPIC-0-WALKING-SKELETON.md", f"../{epic0_file_name}")
            story0_text = re.sub(r"(?m)^(id: .*)$", rf'\1\norigin_workspace_id: "{workspace_id}"', story0_text, count=1)
            story0_file.write_text(story0_text, encoding="utf-8")

        story02_name = f"STORY-{workspace_id}-0000.0002-MIGRATE-EXISTING-DOCUMENTS.md"
        story02_file = stories_dir / story02_name
        if not story02_file.exists():
            story02_text = STORY0_MIGRATION_TEMPLATE.replace("STORY-0.2", f"STORY-{workspace_id}-0000.0002").replace("EPIC-0", f"EPIC-{workspace_id}-0000")
            story02_text = story02_text.replace("epic-0-walking-skeleton/EPIC-0-WALKING-SKELETON.md", f"{epic0_dir_name}/{epic0_file_name}")
            story02_text = story02_text.replace("../EPIC-0-WALKING-SKELETON.md", f"../{epic0_file_name}")
            story02_text = re.sub(r"(?m)^(id: .*)$", rf'\1\norigin_workspace_id: "{workspace_id}"', story02_text, count=1)
            story02_file.write_text(story02_text, encoding="utf-8")
        # Epic 0 is in progress (Story 0.2 open), so the linter checks it;
        # reconcile the hand-written templates so a fresh project starts clean.
        subprocess.run(
            [sys.executable, str(GovernancePaths.load(target).scripts / "reconcile_docs.py"), "--fix", "--epic", "0", "--status", "all"],
            cwd=target,
            check=True,
            stdout=subprocess.DEVNULL,
        )
        print_step("Scaffolded starter Epic 0 (Walking Skeleton)")

    # 8. Initial STATUS.md
    status_path = GovernancePaths.load(target).docs / "STATUS.md"
    if not status_path.exists():
        status_path.write_text(STATUS_MD_SEED.replace("__PROJECT_NAME__", project_name), encoding="utf-8")
        print_step(f"Created initial {GovernancePaths.load(target).docs.relative_to(target)}/STATUS.md")

    # 8b. Governance stamp: name, release version, and update source
    notes_src = GovernancePaths.load(target).destination(stamp_lib.RELEASE_NOTES_PATH)
    notes = notes_src if notes_src.exists() else GovernancePaths.load(SOURCE_ROOT).destination(stamp_lib.RELEASE_NOTES_PATH)
    entries = stamp_lib.parse_release_notes(notes.read_text(encoding="utf-8")) if notes.exists() else []
    existing_stamp = stamp_lib.read_stamp(target)
    stamp_lib.write_stamp(target, {
        **existing_stamp,
        "name": project_name,
        "version": stamp_lib.latest_version(entries) or "",
        "source": stamp_lib.DEFAULT_SOURCE,
        "branch": stamp_lib.DEFAULT_BRANCH,
        "lifecycle_phase": existing_stamp.get("lifecycle_phase") or "pre-release",
        "use_feature_branches": existing_stamp.get("use_feature_branches") or "true",
        "commit": stamp_lib.source_commit(SOURCE_ROOT),
        "updated": stamp_lib.utc_now(),
        "installed_by": "bootstrap",
        "script_hash": stamp_lib.script_hash(target, CANONICAL_GOVERNANCE_FILES),
    })
    print_step(f"Created {stamp_lib.STAMP_FILE}")

    render_installed_documents(target)
    record_installed_hashes(target)

    # 9. Run sync & dashboard generator in target
    print_step("Running initial sync and dashboard generation...")
    subprocess.run(
        [sys.executable, str(GovernancePaths.load(target).scripts / "generate_status_dashboard.py"), "--sync", "--init-roadmap"],
        cwd=target,
        check=True,
    )

    print("\n\033[1;32m🎉 Successfully bootstrapped documentation & governance!\033[0m")
    print(f"To view the dashboard:\n    open {GovernancePaths.load(target).docs / 'dashboard' / 'status-dashboard.html'}\n")
    print(f"To scaffold new work:\n    cd {target}\n    ./govern.py new-epic --slug core --title \"Core Subsystem\"\n")
    paths = GovernancePaths.load(target)
    print(POST_BOOTSTRAP_CHECKLIST.format(templates=paths.templates.relative_to(target), scripts=paths.scripts.relative_to(target)))


POST_BOOTSTRAP_CHECKLIST = """\033[1;33m⚠  POST-BOOTSTRAP CUSTOMIZATION CHECKLIST — do this before scaffolding real work\033[0m
The scaffolded templates and reconciler use project-neutral placeholders, not your stack:
  [ ] {templates}/EPIC-TEMPLATE.md — replace the <...> commands in "Mandatory 3-Phase
      Testing Protocol" with your real setup / test / build / teardown commands
  [ ] {scripts}/reconcile_docs.py — set the same commands in EPIC_TESTING_PROTOCOL_BLOCK and
      the story fallback gates so `--fix` repairs sections with your commands
  [ ] Replace `surfaces: [app]` (templates + DEFAULT_SURFACES in reconcile_docs.py) with
      your real surface names, e.g. [web, api]
  [ ] {templates}/DESIGN-SPEC-TEMPLATE.md — fill in your real client/backend paths
  [ ] AGENTS.md — list your project's test and deploy commands
"""


CANONICAL_GOVERNANCE_FILES = [
    "engine/scripts/document_ids.py",
    "engine/scripts/document_identity.py",
    "engine/scripts/document_resolution.py",
    "engine/scripts/workspace_ids.py",
    "engine/scripts/governance_paths.py",
    "engine/scripts/migrate_directories.py",
    "engine/scripts/migrate_document_ids.py",
    "govern.py",
    "engine/scripts/bootstrap_governance.py",
    "engine/scripts/repair_governance.py",
    "engine/scripts/generate_status_dashboard.py",
    "engine/scripts/reconcile_docs.py",
    "engine/scripts/governance_stamp.py",
    "engine/scripts/governance_edit.py",
    "engine/scripts/dashboard_server.py",
    "engine/dashboard/status-dashboard.template.html",
    "engine/templates/IDEA-TEMPLATE.md",
    "engine/templates/PRD-TEMPLATE.md",
    "engine/templates/EPIC-TEMPLATE.md",
    "engine/templates/STORY-TEMPLATE.md",
    "engine/templates/ADR-TEMPLATE.md",
    "engine/templates/DESIGN-SPEC-TEMPLATE.md",
    "engine/templates/DESIGN-TEMPLATE.md",
    "engine/templates/HANDOFF-TEMPLATE.md",
    "engine/templates/PR-TEMPLATE.md",
    "engine/templates/README.md",
    "engine/guides/STATUS-DASHBOARD.md",
    "engine/guides/GOVERN-COMMANDS.md",
    "engine/guides/FRESH-INSTALL-STARTUP-GUIDE.md",
    "engine/guides/DOCUMENTATION-RECONCILIATION-RUNBOOK.md",
    "engine/guides/DOCUMENTATION-MIGRATION-PROMPTS.md",
    "engine/guides/GOVERNANCE-RELEASE-NOTES.md",
    "engine/guides/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md",
]


GOVERNANCE_KIT_INSTALL_TEMPLATE = """# Agent OS Governance Kit — Install Instructions

This zip is a portable copy of the Agent OS Documentation & Planning
Governance tooling: the scaffolding scripts, the interactive status
dashboard, the canonical document templates (including the DESIGN.md template), and the operator guides
that explain how to use them. It requires nothing but Python 3
(`python3`) already on your machine — no `pip install`, no virtualenv.

## Installing into a brand-new or existing project

1. Unzip this kit somewhere on disk, keeping its `engine/` folder and root
   `govern.py` together. The engine contains scripts, templates, guides and
   dashboard source; project records will be created under `docs/governance/`.
2. Run the bootstrapper against the project you want to set up, from
   wherever you unzipped this kit:

   ```bash
   # Brand-new project (also scaffolds a starter Epic 0):
   python3 engine/scripts/bootstrap_governance.py /path/to/your-project --name "Your Project Name"

   # Existing project (skips the Epic 0 placeholder):
   python3 engine/scripts/bootstrap_governance.py /path/to/your-project --name "Your Project Name" --no-epic0

   # Preview what would be created/changed first, without writing anything:
   python3 engine/scripts/bootstrap_governance.py /path/to/your-project --name "Your Project Name" --analyze
   ```

3. This is non-destructive: an existing `Makefile`, `AGENTS.md`, or
   `README.md` is preserved. Governance-owned files are installed or
   refreshed; project-owned files are never deleted.
4. Once it finishes, `cd` into the project and run:

   ```bash
   ./govern.py dashboard
   open docs/governance/dashboard/status-dashboard.html
   ```

## Updating an already-bootstrapped project

If the target project was already set up with this framework, run
`./govern.py update-governance --archive /path/to/agent-os-governance-kit.zip`.
The updater installs engine-owned files and leaves project records in
`docs/governance/` untouched.

If the project's existing `govern.py` is missing, too old to run the updater,
or cannot import its installed scripts, run the repair runner from this kit.
It invokes the current kit launcher and does not execute Python code from the
target before replacing the old tooling:

```bash
python3 engine/scripts/repair_governance.py --target /path/to/older-project --archive /path/to/agent-os-governance-kit.zip
```

Use `--source /path/to/current-checkout`, `--remote OWNER/REPO --branch BRANCH`,
or omit a source option to use the target's recorded source. After repair, use
the target's new `./govern.py update-governance` command for future updates.

## Editing governed facts

Change a Story, design spec or ADR status, a Story's release, an Epic's horizon, a Release
row, or the project name with `./govern.py set-story-status`, `set-spec-status`,
`set-adr-status`, `set-story-release`, `set-epic`, `set-epic-override`, `set-release`, `set-release-settings` or
`set-project-name`, or with the dashboard's edit controls (`./govern.py dashboard-edit`).
They validate first, keep header lines and README rows in agreement, and never
commit. See `engine/guides/GOVERN-COMMANDS.md` section 4.

## After an update

The updater also seeds files a release introduced that your project owns:
`docs/governance/backlog/ROADMAP.md` if missing, and any missing rows in
`governance/guides/README.md` and `docs/governance/architecture/README.md`. It creates or
appends only, and never overwrites. Tag your Epics for the Roadmap with
`python3 governance/scripts/generate_status_dashboard.py --init-roadmap --sync`.

Read `engine/guides/GOVERNANCE-RELEASE-NOTES.md` (the updater prints the
entries you have not seen). The project's `.governance` file records the
release it is on. Your `AGENTS.md` is never edited by the updater; if it
warns that the governance rules are stale, give the Upgrade Prompt in
`engine/guides/DOCUMENTATION-MIGRATION-PROMPTS.md` (Prompt U) to an AI
coding assistant.

## Full documentation

This kit bundles `engine/guides/GOVERN-COMMANDS.md` (every `govern.py`
command this framework provides) and `engine/guides/STATUS-DASHBOARD.md`
(how the dashboard works) — read those next.
"""


def build_governance_kit(dest: Path | None = None, source: Path | None = None) -> Path:
    """Builds the portable governance kit zip: every file in
    CANONICAL_GOVERNANCE_FILES (that exists) plus a bundled INSTALL.md, so a
    recipient who only has the zip — not this repo — knows how to use it.
    Returns the path written."""
    source = (source or SOURCE_ROOT).resolve()
    dest = (dest or source / "dist" / "agent-os-governance-kit.zip").resolve()
    dest.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as z:
        for rel in CANONICAL_GOVERNANCE_FILES:
            src_file = GovernancePaths.load(source).destination(rel)
            if src_file.exists():
                z.write(src_file, rel)
        z.writestr(".governance", "# Source kit location map\nengine_dir: engine\nproject_docs_dir: docs/governance\n")
        z.writestr("INSTALL.md", GOVERNANCE_KIT_INSTALL_TEMPLATE)
    return dest


def extract_canonical_files(content: str) -> list[str]:
    match = re.search(r"CANONICAL_GOVERNANCE_FILES\s*=\s*\[(.*?)\]", content, re.DOTALL)
    if not match:
        return []
    items: list[str] = []
    for line in match.group(1).splitlines():
        line = line.strip().strip(",").strip("\"'")
        if line and not line.startswith("#"):
            items.append(line)
    return items


def get_github_auth_token() -> str | None:
    # 1. gh CLI if authenticated
    try:
        clean_env = os.environ.copy()
        clean_env.pop("GH_TOKEN", None)
        out = subprocess.check_output(
            ["gh", "auth", "token"],
            env=clean_env,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=3,
        ).strip()
        if out and out.startswith(("gho_", "ghp_", "github_pat_")):
            return out
    except Exception:
        pass

    # 2. git credential fill
    try:
        clean_env = os.environ.copy()
        clean_env.pop("GH_TOKEN", None)
        proc = subprocess.Popen(
            ["git", "credential", "fill"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            env=clean_env,
        )
        stdout, _ = proc.communicate("protocol=https\nhost=github.com\n", timeout=3)
        for line in stdout.splitlines():
            if line.startswith("password="):
                token = line.split("=", 1)[1].strip()
                if token and token.startswith(("gho_", "ghp_", "github_pat_")):
                    return token
    except Exception:
        pass

    # 3. Ambient env var if valid
    for env_var in ("GITHUB_TOKEN", "GH_TOKEN"):
        t = os.environ.get(env_var, "").strip()
        if t and t.startswith(("gho_", "ghp_", "github_pat_")):
            return t

    return None


_MARKDOWN_LINK = re.compile(r"\[([^\]]+)\]\([^)]*\)")


SOURCE_COMMIT_ENV = "_AGENTOS_SOURCE_COMMIT"
ARCHIVE_COMMIT_ENV = "_AGENTOS_ARCHIVE_COMMIT"  # set by govern.py for a downloaded source
REFRESHED_TOOLING_ENV = "_AGENTOS_REFRESHED_TOOLING"


def report_release_and_stamp(target: Path, remote: str, branch: str) -> None:
    """Print release-notes entries newer than the project's stamp, warn if AGENTS.md lacks the
    current governance rules, then advance `.governance`. Runs after the files are synced."""
    stamp = stamp_lib.read_stamp(target)
    notes_path = GovernancePaths.load(target).destination(stamp_lib.RELEASE_NOTES_PATH)
    entries = (
        stamp_lib.parse_release_notes(notes_path.read_text(encoding="utf-8"))
        if notes_path.exists() else []
    )
    pending = stamp_lib.entries_since(entries, stamp.get("version"))
    if pending:
        print_step("Governance release notes since your last update"
                   + ("" if stamp.get("version") else " (entries that need action)"))
        for entry in pending:
            flag = "BREAKING" if entry.breaking else "note"
            print(f"    \033[1;33m[{flag}]\033[0m {entry.version} — {entry.title}")
            for action in entry.actions:
                plain = _MARKDOWN_LINK.sub(r"\1", action)
                print(f"        → {plain}")
        print(f"    Full notes: {stamp_lib.RELEASE_NOTES_PATH}")

    agents_md = target / "AGENTS.md"
    if agents_md.exists():
        agents_text = agents_md.read_text(encoding="utf-8")
        if AGENTS_RULES_MARKER not in agents_text:
            print_step("⚠ AGENTS.md is missing the current governance rules")
            print_info("--update never edits AGENTS.md. Run the Upgrade Prompt (Prompt U in")
            print_info("engine/guides/DOCUMENTATION-MIGRATION-PROMPTS.md) to refresh it.")
        else:
            if "Lifecycle Phase" not in agents_text:
                print_step("⚠ AGENTS.md has no Lifecycle Phase section")
                print_info("--update never edits AGENTS.md. Run the Upgrade Prompt (Prompt U) to add it.")
            if AGENTS_TEST_PLAN_MARKER not in agents_text:
                print_step("⚠ AGENTS.md lacks the current hand-off rule (Test plan vs actual)")
                print_info("--update never edits AGENTS.md. Run the Upgrade Prompt (Prompt U) to merge the")
                print_info("Closing a Story rule; `set-story-status in_review` refuses a Story without that line.")
            if (target / "DESIGN.md").exists() and DESIGN_RULE_MARKER not in agents_text:
                print_step("⚠ This project has a DESIGN.md but AGENTS.md does not tell agents to read it")
                print_info("--update never edits AGENTS.md. Run the Upgrade Prompt (Prompt U) to add the")
                print_info("\"UI work follows DESIGN.md\" rule; until then agents are not pointed at DESIGN.md.")

    if stamp.get("lifecycle_phase") not in stamp_lib.LIFECYCLE_PHASES:
        print_step("⚠ Project lifecycle phase is not set")
        print_info("Assistants add legacy fallbacks and migrations unless they know nobody depends on the old behavior.")
        print_info("Run: ./govern.py set-lifecycle-phase --phase pre-release|beta|live|maintenance")

    stamp.setdefault("name", stamp_lib.git_folder_name(target))
    stamp["source"], stamp["branch"] = remote, branch
    old_version = stamp.get("version") or ""
    stamp["version"] = stamp_lib.latest_version(entries) or old_version
    if old_version and old_version != stamp["version"]:
        stamp["previous_version"] = old_version
    commit = os.environ.get(SOURCE_COMMIT_ENV, "")
    if commit:
        stamp["commit"] = commit
    else:
        stamp.pop("commit", None)  # never keep a commit that no longer describes these files
    stamp["updated"] = stamp_lib.utc_now()
    stamp["installed_by"] = "update"
    stamp["script_hash"] = stamp_lib.script_hash(target, CANONICAL_GOVERNANCE_FILES)
    stamp_lib.write_stamp(target, stamp)
    suffix = f", commit {commit[:7]}" if commit else ""
    print_info(f"✓ {stamp_lib.STAMP_FILE} (version {stamp.get('version') or 'unknown'}{suffix})")


# Index rows for the guides and standards `update_governance()` distributes. A project owns its
# README after bootstrap, so an update adds a missing row but never rewrites an existing one
# (Story 1.30). (README path, document file name, audience, summary)
DISTRIBUTED_INDEX_ROWS = [
    ("engine/guides/README.md", "STATUS-DASHBOARD.md", "AI Agents, Architects & Developers",
     "Interactive visual roadmap dashboard generator, zero-drift synchronization, CLI usage, the optional local edit helper (`./govern.py dashboard-edit`), and template customization"),
    ("engine/guides/README.md", "FRESH-INSTALL-STARTUP-GUIDE.md", "Project Operators & AI Agents",
     "Git setup, governance bootstrap, Phase 0 planning prompts, document refinement, and client-informed design setup"),
    ("engine/guides/README.md", "GOVERN-COMMANDS.md", "AI Agents, Architects & Developers",
     "Complete `govern.py` reference for documentation scaffolding, governance, anti-drift, editing, dashboards, updates, tests, and packaging"),
    ("engine/guides/README.md", "DOCUMENTATION-RECONCILIATION-RUNBOOK.md", "AI Agents, Architects & Developers",
     "Repeatable runbook for auditing and reconciling documentation when templates in `engine/templates/` evolve"),
    ("engine/guides/README.md", "DOCUMENTATION-MIGRATION-PROMPTS.md", "AI Agents & Engineers",
     "Ready-to-use AI agent prompts for migrating legacy documentation into governance, and the Upgrade Prompt for an already-governed project"),
    ("engine/guides/README.md", "GOVERNANCE-RELEASE-NOTES.md", "AI Agents & Engineers",
     "What each governance release changed and what a project must do after `./govern.py update-governance`; the `.governance` stamp records the last release applied"),
    ("engine/guides/README.md", "15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md", "AI Agents, Architects & Developers",
     "The governance standard: Epic/Story/Task taxonomy, status rules, folder placement, and documentation lineage"),
]


def _index_row_cells(header_cells: list[str], name: str, audience: str, summary: str) -> list[str]:
    """One row shaped to a table header: link first; audience, summary and status where named."""
    cells = []
    for pos, head in enumerate(h.lower() for h in header_cells):
        if pos == 0:
            cells.append(f"[`{name}`](./{name})")
        elif any(k in head for k in ("audience", "domain")):
            cells.append(audience)
        elif any(k in head for k in ("summary", "description", "purpose", "scope")):
            cells.append(summary)
        elif "status" in head:
            cells.append("Living")
        else:
            cells.append("")
    return cells


def add_index_row(readme_text: str, name: str, audience: str, summary: str) -> str | None:
    """Append a row for `name` to the README's last table; None if it has no table. A placeholder
    row like `| *(No documents yet)* | | |` is dropped. Existing rows are never touched."""
    lines = readme_text.split("\n")
    last = max((i for i, l in enumerate(lines) if l.lstrip().startswith("|")), default=None)
    if last is None:
        return None
    first = last
    while first > 0 and lines[first - 1].lstrip().startswith("|"):
        first -= 1
    header = [c.strip() for c in lines[first].strip().strip("|").split("|")]
    row = "| " + " | ".join(_index_row_cells(header, name, audience, summary)) + " |"
    block = [l for i, l in enumerate(lines[first:last + 1]) if i < 2 or not l.lstrip().startswith("| *(")]
    return "\n".join(lines[:first] + block + [row] + lines[last + 1:])


def seed_index_rows(target: Path) -> list[str]:
    """Add a README row for every distributed document present but not mentioned (the linter's
    filename-substring test). Returns "<readme>: <file>" for each row added."""
    added: list[str] = []
    for readme_rel, name, audience, summary in DISTRIBUTED_INDEX_ROWS:
        readme = GovernancePaths.load(target).destination(readme_rel)
        if not readme.exists() or not (readme.parent / name).exists():
            continue
        text = readme.read_text(encoding="utf-8")
        if name in text:
            continue
        new = add_index_row(text, name, audience, summary)
        if new is not None:
            readme.write_text(new, encoding="utf-8")
            added.append(f"{readme_rel}: {name}")
    return added


def seed_roadmap(target: Path) -> bool:
    """Seed the project-owned release catalog and generated Roadmap without overwriting them."""
    paths = GovernancePaths.load(target)
    roadmap_dir = paths.docs / "backlog"
    roadmap = roadmap_dir / "ROADMAP.md"
    config = roadmap_dir / "releases.json"
    generator = paths.scripts / "generate_status_dashboard.py"
    if (roadmap.exists() and config.exists()) or not roadmap_dir.exists() or not generator.exists():
        return False
    subprocess.run([sys.executable, str(generator), "--seed-roadmap"], cwd=target, check=True, stdout=subprocess.DEVNULL)
    return roadmap.exists() and config.exists()


def seed_ideas_readme(target: Path) -> bool:
    """Create docs/ideas/README.md if missing; never overwrites."""
    paths = GovernancePaths.load(target)
    if not paths.docs.exists():
        return False
    ideas_dir = paths.docs / "ideas"
    readme = ideas_dir / "README.md"
    if readme.exists():
        return False
    ideas_dir.mkdir(parents=True, exist_ok=True)
    engine_guides = os.path.relpath(paths.engine / "guides", readme.parent).replace(os.sep, "/")
    docs_rel = paths.docs.relative_to(target).as_posix()
    rendered = IDEAS_README_TEMPLATE.replace("docs/ideas/", docs_rel + "/ideas/")
    rendered = rendered.replace("__ENGINE_GUIDES__", engine_guides)
    readme.write_text(rendered, encoding="utf-8")
    return True


def seed_missing_governance_files(target: Path) -> None:
    """Bring in the files a release introduced that the project owns once they exist: create or
    append only, never overwrite. Idempotent (Story 1.30)."""
    seeded_roadmap = seed_roadmap(target)
    seeded_ideas = seed_ideas_readme(target)
    rows = seed_index_rows(target)
    if not seeded_roadmap and not seeded_ideas and not rows:
        print_info("No missing governance files to seed.")
        return
    if seeded_roadmap:
        print_step("Seeded releases.json and generated docs/backlog/ROADMAP.md (every Epic is Unscheduled)")
        print_info("Next: tag your Epics with  python3 scripts/generate_status_dashboard.py --init-roadmap --sync")
    if seeded_ideas:
        print_step("Seeded docs/ideas/README.md")
    if rows:
        print_step(f"Added {len(rows)} missing index row(s)")
        for r in rows:
            print_info(f"✓ {r}")


def source_layout(stamp_text: str | None) -> dict[str, str]:
    """Engine and project document roots recorded by the governance source."""
    layout = {"engine_dir": "governance", "project_docs_dir": "docs/governance"}
    for line in (stamp_text or "").splitlines():
        key, sep, value = line.partition(":")
        if sep and key.strip() in layout and value.strip():
            layout[key.strip()] = value.strip()
        elif sep and key.strip() in {"docs_dir", "scripts_dir"} and value.strip():
            layout[key.strip()] = value.strip()
    return layout


def source_path(canonical: str, layout: dict[str, str]) -> str:
    """Where a canonical manifest path lives in a source repository with the given layout."""
    head, sep, rest = canonical.partition("/")
    # Older source checkouts kept distributed assets under docs_dir/scripts_dir.
    if layout.get("scripts_dir") and layout.get("docs_dir"):
        if head == "engine" and sep:
            if rest.startswith("scripts/"):
                return f"{layout['scripts_dir']}/{rest[len('scripts/'):]}"
            if rest.startswith("templates/"):
                return f"{layout['docs_dir']}/templates/{rest[len('templates/'):]}"
            if rest.startswith("dashboard/"):
                return f"{layout['docs_dir']}/dashboard/{rest[len('dashboard/'):]}"
            if rest.startswith("guides/"):
                name = rest[len("guides/"):]
                folder = "architecture" if name == "15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md" else "user-guides"
                return f"{layout['docs_dir']}/{folder}/{name}"
        if head == "docs" and sep:
            return f"{layout['docs_dir']}/{rest}"
        return canonical
    if sep and head == "engine":
        return f"{layout['engine_dir']}/{rest}"
    if sep and head == "docs":
        return f"{layout['project_docs_dir']}/{rest}"
    return canonical


def _update_governance_impl(
    target: Path,
    remote: str | None = None,
    branch: str | None = None,
    source: Path | None = None,
    source_display: str | None = None,
    force_tooling: bool = False,
    include: tuple[str, ...] = (),
    exclude: tuple[str, ...] = (),
    resume: bool = False,
    rollback: bool = False,
) -> None:
    target = target.resolve()
    launcher_migrated = False
    migrated_tooling: set[str] = set()
    journal_path = target / ".governance-directory-transaction.json"
    if resume or rollback:
        if not journal_path.is_file() or journal_path.is_symlink():
            raise ValueError(f"No safe directory migration journal is available at {journal_path}")
        transaction = json.loads(journal_path.read_text(encoding="utf-8"))
        launcher_migrated = any(
            op.get("ownership") == "updater launcher replacement" for op in transaction.get("operations", [])
        )
        from migrate_directories import execute as execute_directory_migration
        execute_directory_migration(target, transaction, rollback=rollback)
        print_step("Directory migration rolled back" if rollback else "Directory migration resumed")
        if rollback:
            return
    # Explicit flags win, then what this project last recorded in .governance, then the defaults.
    stamp = stamp_lib.read_stamp(target)
    remote = remote or stamp.get("source") or stamp_lib.DEFAULT_SOURCE
    moved_from = remote if stamp_lib.canonical_source(remote) != remote else None
    remote = stamp_lib.canonical_source(remote)
    branch = branch or stamp.get("branch") or stamp_lib.DEFAULT_BRANCH
    legacy_settings = _legacy_target_directory_settings(target)
    if legacy_settings:
        if source is None:
            raise ValueError("Updating this legacy directory layout requires a selected --source, --archive, or --remote bootstrap source")
        if journal_path.exists():
            pending = json.loads(journal_path.read_text(encoding="utf-8"))
            if pending.get("state") not in {"applied", "rolled_back"}:
                raise ValueError(f"Interrupted directory migration exists at {journal_path}; retry with --resume or --rollback")
        from migrate_directories import execute as execute_directory_migration
        from migrate_directories import plan as plan_directory_migration
        from migrate_directories import validate_staged as validate_directory_migration
        migration = plan_directory_migration(
            target,
            project_docs=legacy_settings["project_docs_dir"],
            engine=legacy_settings["engine_dir"],
            include=include,
            exclude=exclude,
        )
        if migration["ambiguous"]:
            paths = "\n".join(
                f'  {path} — choose --include "{path}" or --exclude "{path}"'
                for path in migration["ambiguous"]
            )
            raise ValueError("Resolve ambiguous ownership before update; no files were changed:\n" + paths)
        from migrate_directories import migration_paths as source_paths_for
        source_paths = source_paths_for(source)
        source_launcher = source_paths.destination("govern.py")
        if not source_launcher.is_file():
            raise ValueError(f"Selected updater source is missing its root govern.py: {source_launcher}")
        for operation in migration["operations"]:
            identity = operation.get("ownership")
            if identity != "govern.py" and not (
                isinstance(identity, str) and identity.startswith("engine/scripts/")
            ):
                continue
            if operation.get("locally_modified") and not force_tooling:
                raise ValueError(
                    f"Locally modified {identity} blocks one-shot repair; rerun with --force-tooling"
                )
            source_file = source_paths.destination(identity)
            if not source_file.is_file() or source_file.is_symlink():
                raise ValueError(f"Selected updater source is missing safe tooling file {identity}: {source_file}")
            operation["after"] = base64.b64encode(source_file.read_bytes()).decode()
            migrated_tooling.add(identity)
        installed_before_migration = installed_hashes(target)
        target_launcher = target / "govern.py"
        current_launcher = target_launcher.read_bytes() if target_launcher.is_file() else None
        expected_launcher = installed_before_migration.get("govern.py")
        locally_changed = (current_launcher is not None and expected_launcher and
                            hashlib.sha256(current_launcher).hexdigest() != expected_launcher)
        if locally_changed and not force_tooling:
            raise ValueError("Locally modified govern.py blocks the legacy migration; review it, then rerun with --force-tooling")
        if current_launcher != source_launcher.read_bytes():
            migration["operations"].append({
                "source": "govern.py", "destination": "govern.py",
                "before": base64.b64encode(current_launcher).decode() if current_launcher is not None else None,
                "after": base64.b64encode(source_launcher.read_bytes()).decode(),
                "ownership": "updater launcher replacement",
            })
            migrated_tooling.add("govern.py")
        validate_directory_migration(target, migration, lint=True)
        execute_directory_migration(target, migration)
        launcher_migrated = current_launcher != source_launcher.read_bytes()
        stamp = stamp_lib.read_stamp(target)
    self_updated = False
    installed = installed_hashes(target)
    paths = GovernancePaths.load(target)
    preserved = {rel for rel, expected in installed.items()
                 if paths.destination(rel).is_file() and
                 hashlib.sha256(paths.destination(rel).read_bytes()).hexdigest() != expected}
    if launcher_migrated:
        preserved.discard("govern.py")
    preserved.difference_update(migrated_tooling)
    post_update_only = bool(os.environ.get("_AGENTOS_POST_UPDATE_ONLY"))
    if post_update_only:
        # The replacement files can still differ from the old baseline after re-exec.
        preserved.difference_update(json.loads(os.environ.pop(REFRESHED_TOOLING_ENV, "[]")))
    forced = set()
    if force_tooling and not post_update_only:
        forced = {rel for rel in preserved if rel == "govern.py" or rel.startswith("engine/scripts/")}
    skipped = preserved - forced
    for rel in sorted(skipped):
        print_info(f"Preserving locally modified governance file: {rel}")
    if not post_update_only:
        os.environ.pop(SOURCE_COMMIT_ENV, None)  # the commit is re-learned each run; it survives only the re-exec
    if post_update_only:
        print_step(f"Applying post-update configuration in: {target}")
    else:
        print_step(f"Updating governance tooling in: {target}")

        files_to_sync = list(CANONICAL_GOVERNANCE_FILES)

        if source:
            source = source.resolve()
            print_info(source_display or f"Source: Local directory ({source})")
            # An extracted GitHub archive has no Git history; the launcher passes its commit instead.
            local_commit = stamp_lib.source_commit(source) or os.environ.get(ARCHIVE_COMMIT_ENV, "")
            if local_commit:
                os.environ[SOURCE_COMMIT_ENV] = local_commit
            from migrate_directories import migration_paths as source_paths_for
            source_paths = source_paths_for(source)
            src_bootstrap = source_paths.scripts / "bootstrap_governance.py"
            if src_bootstrap.exists():
                for rf in extract_canonical_files(src_bootstrap.read_text(encoding="utf-8")):
                    if rf not in files_to_sync:
                        files_to_sync.append(rf)
            for rel_str in files_to_sync:
                if rel_str in skipped:
                    continue
                src_file = source_paths.destination(rel_str)
                dst_file = GovernancePaths.load(target).destination(rel_str)
                if src_file.exists():
                    if rel_str == "engine/scripts/bootstrap_governance.py" and (
                        not dst_file.exists() or dst_file.read_bytes() != src_file.read_bytes()
                    ):
                        self_updated = True
                    dst_file.parent.mkdir(parents=True, exist_ok=True)
                    executable = dst_file.stat().st_mode & 0o111 if dst_file.exists() else 0
                    shutil.copy2(src_file, dst_file)
                    # An extracted archive can lack modes: never drop a bit the target already had.
                    dst_file.chmod(dst_file.stat().st_mode | executable)
                    preserved.discard(rel_str)
                    print_info(f"✓ Copied {rel_str}")
                else:
                    print_info(f"⚠ Warning: {rel_str} not found in local source {source}")
        else:
            print_info(f"Source: GitHub (https://github.com/{remote}/tree/{branch})")
            import urllib.error
            import urllib.request

            base_url = f"https://raw.githubusercontent.com/{remote}/{branch}/"
            headers = {"User-Agent": "agent-os-bootstrap/1.0"}
            token = get_github_auth_token()
            if token:
                headers["Authorization"] = f"token {token}"

            # Resolve latest commit SHA to bypass 5-minute CDN branch caching on raw.githubusercontent.com
            target_ref = branch
            try:
                sha_url = f"https://api.github.com/repos/{remote}/commits/{branch}"
                sha_req = urllib.request.Request(
                    sha_url,
                    headers={**headers, "Accept": "application/vnd.github.sha"},
                )
                with urllib.request.urlopen(sha_req, timeout=5) as resp:
                    if resp.status == 200:
                        sha_text = resp.read().decode("utf-8").strip()
                        if len(sha_text) == 40:
                            target_ref = sha_text
                            os.environ[SOURCE_COMMIT_ENV] = sha_text
                            print_info(f"Latest commit: {target_ref[:7]}")
            except Exception:
                pass

            base_url = f"https://raw.githubusercontent.com/{remote}/{target_ref}/"

            # The source repository may keep its docs and scripts in configured directories.
            layout = source_layout(None)
            try:
                with urllib.request.urlopen(urllib.request.Request(base_url + ".governance", headers=headers), timeout=15) as resp:
                    layout = source_layout(resp.read().decode("utf-8"))
            except Exception:
                pass

            updated_count = 0
            downloaded_count = 0
            idx = 0
            while idx < len(files_to_sync):
                rel_str = files_to_sync[idx]
                idx += 1
                if rel_str in skipped:
                    continue
                file_url = base_url + source_path(rel_str, layout)
                dst_file = GovernancePaths.load(target).destination(rel_str)
                dst_file.parent.mkdir(parents=True, exist_ok=True)
                req = urllib.request.Request(file_url, headers=headers)
                try:
                    with urllib.request.urlopen(req, timeout=15) as resp:
                        if resp.status == 200:
                            content = resp.read()
                            existing_content = dst_file.read_bytes() if dst_file.exists() else None
                            if existing_content != content:
                                dst_file.write_bytes(content)
                                if rel_str.endswith(".py"):
                                    st = dst_file.stat()
                                    dst_file.chmod(st.st_mode | 0o111)
                                print_info(f"✓ Updated {rel_str}")
                                if rel_str == "engine/scripts/bootstrap_governance.py":
                                    self_updated = True
                                updated_count += 1
                            else:
                                print_info(f"✓ {rel_str} (up to date)")
                            downloaded_count += 1
                            preserved.discard(rel_str)

                            # Dynamically discover any newly added canonical files from the latest bootstrap script
                            if rel_str == "engine/scripts/bootstrap_governance.py":
                                try:
                                    remote_files = extract_canonical_files(content.decode("utf-8"))
                                    for rf in remote_files:
                                        if rf not in files_to_sync:
                                            files_to_sync.append(rf)
                                except Exception:
                                    pass
                        else:
                            print_info(f"⚠ Failed to download {rel_str}: HTTP {resp.status}")
                except Exception as e:
                    print_info(f"⚠ Error downloading {rel_str}: {e}")

            # If HTTP download failed (e.g. auth issue on private repo), fallback to git shallow clone
            if downloaded_count + len(skipped.intersection(files_to_sync)) < len(files_to_sync):
                print_info("Attempting ephemeral git clone fallback...")
                import tempfile
                with tempfile.TemporaryDirectory(prefix="agentos-gov-sync-") as tmpdir:
                    clean_env = os.environ.copy()
                    clean_env.pop("GH_TOKEN", None)
                    repo_url = f"https://github.com/{remote}.git"
                    try:
                        subprocess.run(
                            ["git", "clone", "--depth", "1", "--branch", branch, repo_url, tmpdir],
                            env=clean_env,
                            check=True,
                            stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL,
                        )
                        tmp_path = Path(tmpdir)
                        if not os.environ.get(SOURCE_COMMIT_ENV):
                            cloned = stamp_lib.source_commit(tmp_path)
                            if cloned:
                                os.environ[SOURCE_COMMIT_ENV] = cloned
                        stamp_file = tmp_path / ".governance"
                        clone_layout = source_layout(stamp_file.read_text(encoding="utf-8") if stamp_file.exists() else None)
                        clone_bootstrap = tmp_path / source_path("engine/scripts/bootstrap_governance.py", clone_layout)
                        if clone_bootstrap.exists():
                            for rf in extract_canonical_files(clone_bootstrap.read_text(encoding="utf-8")):
                                if rf not in files_to_sync:
                                    files_to_sync.append(rf)
                        for rel_str in files_to_sync:
                            if rel_str in skipped:
                                continue
                            src_file = tmp_path / source_path(rel_str, clone_layout)
                            dst_file = GovernancePaths.load(target).destination(rel_str)
                            if src_file.exists():
                                existing_content = dst_file.read_bytes() if dst_file.exists() else None
                                new_content = src_file.read_bytes()
                                if existing_content != new_content:
                                    dst_file.parent.mkdir(parents=True, exist_ok=True)
                                    shutil.copy2(src_file, dst_file)
                                    if rel_str.endswith(".py"):
                                        st = dst_file.stat()
                                        dst_file.chmod(st.st_mode | 0o111)
                                    print_info(f"✓ Synced {rel_str} via git")
                                    if rel_str == "engine/scripts/bootstrap_governance.py":
                                        self_updated = True
                                    updated_count += 1
                                else:
                                    print_info(f"✓ {rel_str} (up to date)")
                                preserved.discard(rel_str)
                    except Exception as e:
                        print_info(f"⚠ Git fallback error: {e}")

            if updated_count > 0:
                print_step(f"Refreshed {updated_count} updated file(s) from GitHub.")
            else:
                print_step(f"All {len(files_to_sync)} canonical governance files are already up to date.")

        # If bootstrap_governance.py was updated and hasn't re-executed yet, reload so the
        # new post-sync logic (stamp and release notes) runs from the new code.
        if self_updated and not os.environ.get("_AGENTOS_BOOTSTRAP_REEXEC"):
            os.environ["_AGENTOS_BOOTSTRAP_REEXEC"] = "1"
            os.environ["_AGENTOS_POST_UPDATE_ONLY"] = "1"
            os.environ[REFRESHED_TOOLING_ENV] = json.dumps(sorted(forced - preserved))
            os.execv(sys.executable, [sys.executable] + sys.argv)

    govern_path = target / "govern.py"
    if govern_path.exists() and os.name != "nt":
        govern_path.chmod(govern_path.stat().st_mode | 0o111)
        print_info("govern.py is executable.")

    seed_missing_governance_files(target)

    if moved_from:
        print_step(f"Governance is now published from {remote} (was {moved_from}); recording it in .governance")

    render_installed_documents(target, preserved)
    record_installed_hashes(target, preserved)
    report_release_and_stamp(target, remote, branch)

    # Run dashboard generator in target
    generator_script = GovernancePaths.load(target).scripts / "generate_status_dashboard.py"
    if generator_script.exists():
        print_step("Regenerating docs/dashboard/status-dashboard.html with updated generator...")
        subprocess.run(
            [sys.executable, str(generator_script)],
            cwd=target,
            check=True,
        )

    print("\n\033[1;32m🎉 Successfully updated governance tooling & status dashboard!\033[0m")


def _paths_overlap(left: Path, right: Path) -> bool:
    return left == right or left.is_relative_to(right) or right.is_relative_to(left)


def _validate_archive(archive: Path) -> dict[str, bytes]:
    """Read a governance kit after validating every member; never extract untrusted paths."""
    if not archive.is_file():
        raise ValueError(f"Governance archive does not exist or is not a file: {archive}")
    contents: dict[str, bytes] = {}
    try:
        with zipfile.ZipFile(archive) as package:
            total_size = 0
            if len(package.infolist()) > 256:
                raise ValueError("Governance archive contains too many entries")
            for info in package.infolist():
                name = info.filename
                path = Path(name)
                if (not name or "\\" in name or path.is_absolute() or
                        any(part in ("", ".", "..") for part in name.rstrip("/").split("/"))):
                    raise ValueError(f"Unsafe path in governance archive: {name!r}")
                mode = info.external_attr >> 16
                if mode and (mode & 0o170000) == 0o120000:
                    raise ValueError(f"Symlink entry in governance archive: {name!r}")
                if info.is_dir():
                    continue
                if name in contents:
                    raise ValueError(f"Duplicate path in governance archive: {name!r}")
                if info.file_size > 25_000_000:
                    raise ValueError(f"Oversized file in governance archive: {name!r}")
                total_size += info.file_size
                if total_size > 100_000_000:
                    raise ValueError("Governance archive exceeds the 100 MB unpacked size limit")
                contents[name] = package.read(info)
    except (zipfile.BadZipFile, OSError, RuntimeError) as exc:
        raise ValueError(f"Invalid governance archive {archive}: {exc}") from exc
    missing = sorted(set(CANONICAL_GOVERNANCE_FILES) - contents.keys())
    if missing:
        raise ValueError("Governance archive is missing required canonical files: " + ", ".join(missing))
    return contents


_LEGACY_DIRECTORY_DEFAULTS = {"engine_dir": "governance", "project_docs_dir": "docs/governance"}


def _legacy_target_directory_settings(target: Path) -> dict[str, str] | None:
    """Return default split roots for an older install that needs an in-update migration."""
    stamp_path = target / stamp_lib.STAMP_FILE
    if not stamp_path.is_file():
        return None
    stamp = stamp_lib.read_stamp(target)
    if set(_LEGACY_DIRECTORY_DEFAULTS) <= stamp.keys():
        GovernancePaths.load(target)
        return None
    if {"docs_dir", "scripts_dir"} <= stamp.keys():
        for key in ("docs_dir", "scripts_dir"):
            value = Path(stamp[key])
            if value.is_absolute() or ".." in value.parts or not (target / value).resolve().is_relative_to(target.resolve()):
                raise ValueError(f"Unsafe {key} in legacy .governance: {stamp[key]}")
        return dict(_LEGACY_DIRECTORY_DEFAULTS)
    raise ValueError(".governance must explicitly contain engine_dir and project_docs_dir for the current installation.")


def update_governance(
    target: Path,
    remote: str | None = None,
    branch: str | None = None,
    source: Path | None = None,
    archive: Path | None = None,
    require_governed_target: bool = False,
    force_tooling: bool = False,
    include: tuple[str, ...] = (),
    exclude: tuple[str, ...] = (),
    resume: bool = False,
    rollback: bool = False,
) -> None:
    target = target.resolve()
    if source and archive:
        raise ValueError("Choose only one source: --source or --archive")
    if not target.is_dir():
        raise ValueError(f"Target directory must already exist: {target}")
    if require_governed_target:
        if not (target / ".governance").is_file():
            raise ValueError(f"Target is not a governed project (missing .governance): {target}")

    resolved_target_directories = None if (resume or rollback) else _legacy_target_directory_settings(target)
    if require_governed_target:
        if resolved_target_directories is None and not (resume or rollback):
            GovernancePaths.load(target)  # validates explicit directory settings and boundaries
    if source:
        source = source.resolve()
        if not source.is_dir():
            raise ValueError(f"Local governance source is not a directory: {source}")
        if _paths_overlap(target, source):
            raise ValueError("Target and local source directories must not overlap")
        from migrate_directories import migration_paths as source_paths_for
        source_paths_for(source)
    if archive:
        archive = archive.resolve()
        if archive == target or archive.is_relative_to(target):
            raise ValueError("Governance archive must be outside the target directory")
        contents = _validate_archive(archive)
        import tempfile
        with tempfile.TemporaryDirectory(prefix="agentos-governance-archive-") as temp:
            source_root = Path(temp)
            for name, content in contents.items():
                destination = source_root / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                destination.write_bytes(content)
            _update_governance_impl(
                target, remote=remote, branch=branch, source=source_root,
                source_display=f"Source: Governance archive ({archive})",
                force_tooling=force_tooling, include=include, exclude=exclude,
                resume=resume, rollback=rollback,
            )
        return
    _update_governance_impl(target, remote=remote, branch=branch, source=source,
                            force_tooling=force_tooling, include=include, exclude=exclude,
                            resume=resume, rollback=rollback)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Bootstrap or update Agent OS documentation and governance into any target repository."
    )
    parser.add_argument(
        "target",
        type=Path,
        nargs="?",
        default=None,
        help="Path to the target repository or directory (defaults to current working directory).",
    )
    parser.add_argument(
        "--update",
        action="store_true",
        help="Pull and update governance scripts and templates from GitHub without touching project backlog or documents.",
    )
    parser.add_argument(
        "--remote",
        type=str,
        default=None,
        help="GitHub repository to pull updates from in format 'owner/repo' (default: `source` in .governance, else aglass1906/agent-os-governance).",
    )
    parser.add_argument(
        "--branch",
        type=str,
        default=None,
        help="Git branch to fetch from GitHub (default: `branch` in .governance, else master).",
    )
    parser.add_argument(
        "--source",
        type=Path,
        default=None,
        help="Optional local path to source agent-os repo instead of pulling from GitHub.",
    )
    parser.add_argument(
        "--archive",
        type=Path,
        default=None,
        help="Optional offline governance kit zip; mutually exclusive with --source.",
    )
    parser.add_argument(
        "--force-tooling",
        action="store_true",
        help="Replace locally modified govern.py and distributed scripts during an update.",
    )
    parser.add_argument("--include", action="append", default=[], metavar="PATH",
                        help="Treat an ambiguous legacy file as governance-owned (repeatable).")
    parser.add_argument("--exclude", action="append", default=[], metavar="PATH",
                        help="Leave an ambiguous legacy file in place (repeatable).")
    recovery = parser.add_mutually_exclusive_group()
    recovery.add_argument("--resume", action="store_true", help="Resume an interrupted in-update directory migration.")
    recovery.add_argument("--rollback", action="store_true", help="Roll back an interrupted in-update directory migration.")
    parser.add_argument(
        "--name",
        type=str,
        default=None,
        help="Project name (defaults to the target folder name).",
    )
    parser.add_argument(
        "--no-epic0",
        action="store_true",
        help="Do not scaffold starter Epic 0.",
    )
    parser.add_argument(
        "--no-readme",
        action="store_true",
        help="Do not modify or create root README.md with status links.",
    )
    parser.add_argument(
        "--design",
        action="store_true",
        help="Also create DESIGN.md (UX and layout rules) at the project root if it does not exist.",
    )
    parser.add_argument(
        "--analyze",
        "--dry-run",
        action="store_true",
        help="Analyze target repository and print a preview of planned changes without modifying any files.",
    )
    args = parser.parse_args()
    target_was_explicit = args.target is not None
    args.target = (args.target or Path.cwd()).resolve()

    if args.update:
        try:
            update_governance(
                args.target, remote=args.remote, branch=args.branch, source=args.source,
                archive=args.archive, require_governed_target=target_was_explicit,
                force_tooling=args.force_tooling, include=tuple(args.include), exclude=tuple(args.exclude),
                resume=args.resume, rollback=args.rollback,
            )
        except ValueError as exc:
            print(f"Error: {exc}", file=sys.stderr)
            return 1
        return 0

    project_name = stamp_lib.project_name(args.target, args.name)
    if args.analyze:
        analyze_project(args.target, project_name, not args.no_epic0, not args.no_readme)
    else:
        bootstrap_project(args.target, project_name, not args.no_epic0, not args.no_readme, create_design=args.design)
    return 0


if __name__ == "__main__":
    sys.exit(main())
