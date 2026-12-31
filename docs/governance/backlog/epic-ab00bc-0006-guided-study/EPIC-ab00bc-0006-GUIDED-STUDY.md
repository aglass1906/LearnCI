---
id: "EPIC-ab00bc-0006"
title: "Guided Study"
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

# Epic ab00bc-6 — Guided Study

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟦 Planned  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers focused, block-by-block study. `LearnCI/Study/` defines a shared `StudyBlock` layer with one-block playback, looping, notes, and saved words. YouTube and podcasts use it today, and active items appear under **Learn → Studying**. **Learn → Comprehensive Learning** explains the learning method.

Story 1.1 removes the legacy guided story path. This Epic is where scene study for published stories will be planned.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: the "Client consumption and learning reuse" section of `SPEC-f02a88-0001` in `LearnCI_Mac`; [`controlled_study_mode_plan.md`](../../../../docs/plans/plans/controlled_study_mode_plan.md); [`youtube_study_mode_plan.md`](../../../../docs/plans/plans/youtube_study_mode_plan.md); [`podcast_study_mode_plan.md`](../../../../docs/plans/plans/podcast_study_mode_plan.md).
- **Compatibility stance**: follows project phase (`pre-release`).
- **Core Invariants**:
  1. Each content type supplies blocks through a `StudyBlockSource` and reuses the shared study session.
  2. Story study uses published vocabulary, grammar, translations, and audio, with no runtime AI calls.
  3. Study progress is private and stored outside the package. `MediaStudyState` is local only today.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| — | No Stories yet | 🟦 Planned | Scaffold with `./govern.py new-story --epic-id ab00bc-6 --slug <slug> --title "<Title>"` |

**Candidate work, not yet scaffolded**
- **Scene study**: a Read, Listen, Look Up, and Shadow path for each scene of a published story.
- **Grammar review**: group published grammar occurrences for review.
- **Dialogue practice**: the learner takes one character's lines while the app plays the others.
- **Synced study state**: sync `MediaStudyState` and study notes across devices.
- **Generic media**: study audio from any URL in Favorites or the resource library.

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
