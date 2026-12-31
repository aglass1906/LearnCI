# Standard Engineering Documentation Templates (`governance/templates`)

> **Index Level:** Subdirectory Index  
> **Master Hub:** [`../README.md`](../README.md)  
> **Governance Standard:** [`../architecture/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md`](../architecture/15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md) · [`../../AGENTS.md`](../../../AGENTS.md)  
> **Status Policy:** **Living Standards**

This directory contains canonical starter templates for engineering plans, story specifications, architectural decision records (ADRs), and technical design specs. AI agents and developers must use these templates when creating new documentation.

Scaffold commands create workspace-qualified IDs for local work. The shared ID without
the workspace token is the canonical form for checked-in documents and pull-request
references. Keep `origin_workspace_id` when a document is shared so a returning copy
can be distinguished from a collision.

There is currently no CLI command to convert a local file and its references to the
shared form. `migrate-document-ids` handles legacy names toward the local working
form; it is not a publish or conversion command.

---

## 📋 Available Templates

| Template | File Path | When to Use | Output Destination |
|---|---|---|---|
| **Idea Scratchpad** | [`IDEA-TEMPLATE.md`](IDEA-TEMPLATE.md) | Early back-of-napkin concepts, rough sketches, and open questions before PRD or Epic breakdown | Local `IDEA-<workspace>-####-<slug>.md`; shared `IDEA-####-<slug>.md` |
| **Product Requirements Document** | [`PRD-TEMPLATE.md`](PRD-TEMPLATE.md) | Product goals, journeys, scope, and optional related-document links | Local `PRD-<workspace>-####-<slug>.md`; shared `PRD-####-<slug>.md` |
| **Epic Execution Plan** | [`EPIC-TEMPLATE.md`](EPIC-TEMPLATE.md) | Initiative plan, architecture lineage, and optional related-document links | Local `epic-<workspace>-####-<slug>/EPIC-<workspace>-####-<SLUG>.md`; shared `epic-####-<slug>/EPIC-####-<SLUG>.md` |
| **Story Specification** | [`STORY-TEMPLATE.md`](STORY-TEMPLATE.md) | Testable Epic deliverable, implementation criteria, and related-document links | Local `STORY-<workspace>-####.####-<SLUG>.md`; shared `STORY-####.####-<SLUG>.md` |
| **Architecture Decision Record** | [`ADR-TEMPLATE.md`](ADR-TEMPLATE.md) | Fundamental design choices, trade-offs, and optional related-document links | Local `ADR-<workspace>-####-<slug>.md`; shared `ADR-####-<slug>.md` |
| **Feature Design Spec** | [`DESIGN-SPEC-TEMPLATE.md`](DESIGN-SPEC-TEMPLATE.md) | UI/UX, protocols, state transitions, and optional related-document links | Local `SPEC-<workspace>-####-<slug>.md`; shared `SPEC-####-<slug>.md` |
| **UX Design** | [`DESIGN-SPEC-TEMPLATE.md`](DESIGN-SPEC-TEMPLATE.md) | User flows, layouts, and interaction detail | Local `UX-<workspace>-####-<slug>.md`; shared `UX-####-<slug>.md` |
| **Project Design Rules** | [`DESIGN-TEMPLATE.md`](DESIGN-TEMPLATE.md) | Recording a project's UX principles, layout rules and component conventions so agents stay consistent | `DESIGN.md` (repository root) |
| **Session Handoff** | [`HANDOFF-TEMPLATE.md`](HANDOFF-TEMPLATE.md) | Documenting multi-commit progress, test evidence, and remaining gates | Local `HANDOFF-<workspace>-####-<slug>.md`; shared `HANDOFF-####-<slug>.md` |
| **PR Completion Report** | [`PR-TEMPLATE.md`](PR-TEMPLATE.md) | Pull request summary and delivery evidence | Local `PR-<workspace>-####-<slug>.md`; shared `PR-####-<slug>.md` |
| **Pull Request Completion** | [`PR-TEMPLATE.md`](PR-TEMPLATE.md) | Standardizing pull request summaries, test evidence, and checklists | `.github/pull_request_template.md` or PR notes |

---

## 🚀 Quick Starter Commands

### Option A: Automated via `govern.py` (Recommended)
```bash
# 0. Capture an early back-of-napkin Idea
./govern.py new-idea --slug offline-sync --title "Offline Sync"

# 1. Scaffold a new Product Requirements Document (PRD)
./govern.py new-prd --slug member-portal --title "Member Portal"

# 2. Scaffold a new Epic directory, plan, and stories/ folder
./govern.py new-epic --slug fleet-mesh --title "Fleet Mesh"

# 3. Scaffold a new Story specification inside its parent Epic
./govern.py new-story --epic-id <epic-id> --slug mesh-protocol --title "Mesh Protocol"

# 4. Scaffold a new Architecture Decision Record (auto-pads ID to 4 digits)
./govern.py new-adr --slug stream-compression --title "Stream Compression"

# 5. Scaffold a new Feature Design Spec
./govern.py new-design-spec --slug multi-window-studio --title "Multi-Window Studio"
./govern.py new-ux-design --slug multi-window-studio --title "Multi-Window Studio UX"

# 6. Scaffold a new Session Handoff document
./govern.py new-handoff --epic-id <epic-id>

# 7. Scaffold the project's DESIGN.md (root; refuses to overwrite)
./govern.py new-design

# 8. Install default GitHub PR template or scaffold PR completion note
./govern.py new-pr --slug delivery --title "Delivery report"
```

### Option B: Install a GitHub Pull Request Template
```bash
# Numbered governance documents must be scaffolded with ./govern.py new-*.
# This copy is an optional unnumbered GitHub UI template.
mkdir -p .github && cp governance/templates/PR-TEMPLATE.md .github/pull_request_template.md
```

---

## 🏷️ Numbering Rules Summary

* **Working and shared IDs**: Local scaffold IDs include the workspace token; shared IDs omit it and are the canonical checked-in and pull-request form. Retain `origin_workspace_id` on shared documents.
* **Story Numbering**: IDs use `STORY-<workspace>-####.####` locally and `STORY-####.####` when shared; the child sequence is scoped to its parent Epic. In prose, use `Story N.M`; add the workspace token when needed to disambiguate.
* **Allocation**: `./govern.py new-*` selects the next ID from current filenames and Git history; do not choose or copy a number manually.
* **Other numbered types**: Idea, Epic, ADR, PRD, SPEC, UX, HANDOFF, and PR follow the local/shared forms in the table above.
