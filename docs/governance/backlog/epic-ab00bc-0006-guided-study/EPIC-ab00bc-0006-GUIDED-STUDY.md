---
id: "EPIC-ab00bc-0006"
title: "Guided Study"
type: "epic-plan"
status: "in_progress"
created: "2026-12-30"
updated: "2026-12-31"
surfaces:
  - ios
stories_total: 2
stories_done: 1
origin_workspace_id: "ab00bc"
horizon: "now"
---

# Epic ab00bc-6 — Guided Study

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟨 In Progress  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers focused study in the LearnCI iOS app. YouTube and podcasts already use the shared `StudyBlock` workspace in `LearnCI/Study/`, with one-block playback, looping, notes, and saved words. Active items appear under **Learn → Studying**. **Learn → Comprehensive Learning** explains the learning method.

Story 1.1 removed the legacy guided story path. The planned Stories restore scene study for published stories, including Story Books: each scene runs **Read**, **Listen**, **Look Up**, and **Shadow**.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: the "Client consumption and learning reuse" section of `SPEC-f02a88-0001` in `LearnCI_Mac`; [`controlled_study_mode_plan.md`](../../../../docs/plans/plans/controlled_study_mode_plan.md); [`youtube_study_mode_plan.md`](../../../../docs/plans/plans/youtube_study_mode_plan.md); [`podcast_study_mode_plan.md`](../../../../docs/plans/plans/podcast_study_mode_plan.md).
- **Compatibility stance**: follows project phase (`pre-release`).
- **Core Invariants**:
  1. YouTube and podcasts supply blocks through a `StudyBlockSource` and reuse the shared study session. Published stories use the scene path and read content only through the shared story adapter.
  2. Story study uses published vocabulary, grammar, translations, and audio, with no runtime AI calls.
  3. Study progress is private and stored outside the package. `MediaStudyState` is local only today.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| [`Story ab00bc-6.1`](./stories/STORY-ab00bc-0006.0001-STORY-SCENE-STUDY.md) | Story Scene Study | ✅ Completed | [`STORY-ab00bc-0006.0001`](./stories/STORY-ab00bc-0006.0001-STORY-SCENE-STUDY.md) |
| [`Story ab00bc-6.2`](./stories/STORY-ab00bc-0006.0002-STORY-SCENE-LOOKUP-SHADOW.md) | Story Scene Look Up & Shadow | 🟪 Close-out | [`STORY-ab00bc-0006.0002`](./stories/STORY-ab00bc-0006.0002-STORY-SCENE-LOOKUP-SHADOW.md) |

**Later work, not yet scaffolded**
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
