---
id: "EPIC-ab00bc-0008"
title: "Progress & Coaching"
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

# Epic ab00bc-8 — Progress & Coaching

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟦 Planned  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers motivation and progress tracking. The **Dashboard** shows learning stats, streaks, today's breakdown, the input roadmap, coaching, and the global leaderboard. The **Insights** tab holds activity history, progress, moods, and coaching check-ins.

This feature already ships. The Epic collects future work on tracking, goals, and coaching.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: [`ios_coaching_plan.md`](../../../../docs/plans/plans/ios_coaching_plan.md); [`streaks_implementation_plan.md`](../../../../docs/plans/plans/streaks_implementation_plan.md); [`ios-swiftui.md`](../../../../agent-os/standards/ios-swiftui.md).
- **Compatibility stance**: follows project phase (`pre-release`). Keep the operator's activity history.
- **Core Invariants**:
  1. Every feature records learning time as `UserActivity`, and `StatsManager` derives totals and streaks from it.
  2. Dashboard cards use `LayoutCardView`.
  3. Activity, daily feedback, and check-ins are saved locally first and synced per user.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| — | No Stories yet | 🟦 Planned | Scaffold with `./govern.py new-story --epic-id ab00bc-8 --slug <slug> --title "<Title>"` |

**Candidate work, not yet scaffolded**
- **Story time**: confirm that reading and listening in the new story reader record `UserActivity`, which Story ab00bc-1.1 does not specify.
- **Today's plan**: restore a daily plan card on the Dashboard for published stories.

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
