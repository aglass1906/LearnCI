---
id: "EPIC-ab00bc-0007"
title: "Resource Library & Favorites"
type: "epic-plan"
status: "planned"
created: "2026-12-30"
updated: "2026-12-30"
surfaces:
  - ios
stories_total: 0
stories_done: 0
origin_workspace_id: "ab00bc"
horizon: "far"
---

# Epic ab00bc-7 — Resource Library & Favorites

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟦 Planned  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers curated outside resources and the learner's favorites. **Input → The Library** lists podcasts, YouTube channels, books, websites, and web scans from `learning_resources`, filtered by type and level, and lets learners submit a resource. Favorites, opened from the header, collect channels, videos, websites, podcast shows and episodes, and web scans. `WebScanView` finds YouTube videos embedded in a web page.

This feature already ships. The Epic collects future work on discovery and saved resources.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: [`data-sync.md`](../../../../agent-os/standards/data-sync.md); LearnCI Studio Epic f02a88-2 (Language Learning Resource Library).
- **Compatibility stance**: follows project phase (`pre-release`). Keep the operator's favorites.
- **Core Invariants**:
  1. Resources come from `learning_resources`, and learner submissions are sent as drafts.
  2. Favorites are identified by a stable consumption URL and sync per user through `SyncManager`.
  3. Opening a resource hands off to the feature that plays or shows that content.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| — | No Stories yet | 🟦 Planned | Scaffold with `./govern.py new-story --epic-id ab00bc-7 --slug <slug> --title "<Title>"` |

**Candidate work, not yet scaffolded**
- **Studio-curated resources**: adopt any new resource fields published by LearnCI Studio's resource library.

### Mandatory Acceptance Gate for Every Story
Before marking any story complete, the implementing agent must:
1. Self-audit code, schema, and protocol contracts for diff hygiene and defect remediation.
2. Reconcile living design documentation (`docs/governance/design-specs` or `docs/governance/architecture`) to ensure code and specs never diverge.
3. Run the project's automated test suite and document the human verification procedure.
4. Record commands, outputs, and verification evidence in the story handoff.

### Two-Tier Documentation Invariant
- **Tier 1 (Story Task — Mandatory)**: Every code story that modifies APIs, schemas, UI states, or invariants must include an atomic task to update the corresponding feature design spec (`docs/governance/design-specs`) or architecture spec (`docs/governance/architecture`).
- **Tier 2 (Epic Story — Large Initiatives)**: For complex multi-story Epics (5+ stories or major architectural initiatives), scope a concluding story (e.g. `Story X.Z — Subsystem Architectural Consolidation, Sequence Diagrams & Runbook`) to synthesize end-to-end system flows and operator runbooks.

---

## 4. Verification & Testing Strategy

### Mandatory 3-Phase Testing Protocol
```bash
# Phase 1: Setup
# No setup required.

# Phase 2: Test Execution
xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests
./govern.py lint-docs

# Phase 3: Teardown & Cleanup
git worktree prune
git status --short
```
