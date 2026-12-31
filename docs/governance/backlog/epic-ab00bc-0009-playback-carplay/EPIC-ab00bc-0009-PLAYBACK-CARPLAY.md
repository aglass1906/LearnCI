---
id: "EPIC-ab00bc-0009"
title: "Shared Playback & CarPlay"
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

# Epic ab00bc-9 — Shared Playback & CarPlay

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟦 Planned  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers listening that spans features: the shared `AudioManager`, the persistent media queue, the mini player, Continue Listening, downloads, lock-screen controls, and CarPlay. The CarPlay code under `LearnCI/CarPlay/` is an early prototype, and further CarPlay-only work waits for Apple to approve the audio entitlement.

Story 1.1 hides story entries in CarPlay. This Epic is where stories return to the shared listening surfaces.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: [`CarPlay_Implementation_Plan.md`](../../../../docs/Implementation_Plans/CarPlay_Implementation_Plan.md); the "Client consumption and learning reuse" section of `SPEC-f02a88-0001` in `LearnCI_Mac`.
- **Compatibility stance**: follows project phase (`pre-release`).
- **Core Invariants**:
  1. All playback surfaces control the same player and queue.
  2. CarPlay is audio only, with no reading, games, quizzes, or setup.
  3. Shared playback improvements must be useful on the phone even without CarPlay approval.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| — | No Stories yet | 🟦 Planned | Scaffold with `./govern.py new-story --epic-id ab00bc-9 --slug <slug> --title "<Title>"` |

**Candidate work, not yet scaffolded**
- **Stories in the queue and Continue Listening**: restore story entries using the episode list from Story ab00bc-4.1 and saved progress from Epic ab00bc-1.
- **Offline stories**: download a whole story and keep a session on one complete cached revision.
- **CarPlay stories**: browse and play published stories after the entitlement is approved.
- **Device testing**: check resume, interruptions, Bluetooth, and AirPlay on physical devices.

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
