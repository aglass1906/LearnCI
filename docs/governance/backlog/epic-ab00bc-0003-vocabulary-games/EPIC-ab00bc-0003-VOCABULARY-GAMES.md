---
id: "EPIC-ab00bc-0003"
title: "Vocabulary Games"
type: "epic-plan"
status: "in_progress"
created: "2026-12-30"
updated: "2027-01-01"
surfaces:
  - ios
stories_total: 3
stories_done: 2
origin_workspace_id: "ab00bc"
horizon: "now"
---

# Epic ab00bc-3 — Vocabulary Games

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟨 In Progress  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers the vocabulary games under **Input → Games**: Memory Match, Multiple Choice, Listening Challenge, Column Connect, Word Crush, and Word Rain. They share the setup, play, and results flow in `GameView` and `GameSessionViewModel`.

The planned Stories let learners play these games with vocabulary and audio from a published story, and add two ordering games built from story text and scenes.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: the "Client consumption and learning reuse" section of `SPEC-f02a88-0001` in `LearnCI_Mac`; [`game-engine.md`](../../../../agent-os/standards/game-engine.md); [`Game_Flow_Lifecycle.md`](../../../../docs/architecture/Game_Flow_Lifecycle.md); [`games_end_user_polish_plan.md`](../../../../docs/plans/plans/games_end_user_polish_plan.md).
- **Compatibility stance**: follows project phase (`pre-release`).
- **Core Invariants**:
  1. Every game runs through the shared session lifecycle and records its time in `UserActivity`.
  2. Story exercises are derived deterministically from the published package, with no runtime AI calls.
  3. A game or game option is offered only when the story has enough distinct content for it.
  4. A session started from a story never falls back to an unrelated deck.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| [`Story ab00bc-3.1`](./stories/STORY-ab00bc-0003.0001-STORY-VOCABULARY-GAMES.md) | Story Vocabulary Games | ✅ Completed | [`STORY-ab00bc-0003.0001`](./stories/STORY-ab00bc-0003.0001-STORY-VOCABULARY-GAMES.md) |
| [`Story ab00bc-3.2`](./stories/STORY-ab00bc-0003.0002-STORY-LISTENING-CHALLENGE.md) | Story Listening Challenge | ✅ Completed | [`STORY-ab00bc-0003.0002`](./stories/STORY-ab00bc-0003.0002-STORY-LISTENING-CHALLENGE.md) |
| [`Story ab00bc-3.3`](./stories/STORY-ab00bc-0003.0003-ORDERING-GAMES.md) | Word Order & Scene Ordering Games | 🟪 Close-out | [`STORY-ab00bc-0003.0003`](./stories/STORY-ab00bc-0003.0003-ORDERING-GAMES.md) |

**Later work, not yet scaffolded**
- **Curated game banks**: load `GameBankPayload` banks from LearnCI Studio's Game Content Forge (Epic f02a88-4) once a delivery path exists.
- **Interactive fiction**: a player for Studio's `adventure_graph_json` format, if that format is adopted.
- **Synced game preferences**: sound and haptic preferences are stored only on the device today.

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
./scripts/sync-contracts.sh

# Phase 2: Test Execution
xcodebuild test -project LearnCI.xcodeproj -scheme LearnCI -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:LearnCITests
./govern.py lint-docs

# Phase 3: Teardown & Cleanup
# Stop any local Supabase stack started for verification.
git worktree prune
git status --short
```
