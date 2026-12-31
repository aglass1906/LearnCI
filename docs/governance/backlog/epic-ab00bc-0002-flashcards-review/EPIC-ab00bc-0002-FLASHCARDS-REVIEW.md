---
id: "EPIC-ab00bc-0002"
title: "Flashcards & Review"
type: "epic-plan"
status: "in_progress"
created: "2026-12-30"
updated: "2026-12-31"
surfaces:
  - ios
stories_total: 3
stories_done: 2
origin_workspace_id: "ab00bc"
horizon: "now"
---

# Epic ab00bc-2 — Flashcards & Review

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟨 In Progress  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers vocabulary review in the LearnCI iOS app: flashcard decks, saved study words, and review scheduling. Learners browse bundled decks under **Input → Flashcards**, study them in `FlashcardGameView`, and review words saved from other features under **Learn → Saved Study Words**.

The planned Stories build flashcard decks directly from published stories, let learners save words and sentences while reading, and add review scheduling that lasts beyond a single session.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: the "Client consumption and learning reuse" section of `SPEC-f02a88-0001` in `LearnCI_Mac`; [`srs_strategy_overview.md`](../../../../docs/plans/plans/srs_strategy_overview.md); [`game-engine.md`](../../../../agent-os/standards/game-engine.md); [`implementation_plan_media_completion.md`](../../../../docs/plans/plans/implementation_plan_media_completion.md).
- **Compatibility stance**: follows project phase (`pre-release`). Keep the operator's existing saved study words.
- **Core Invariants**:
  1. `CardDeck` and `LearningCard` remain the only deck and card models. Story decks are derived on the device from the published package.
  2. Story decks and saved story words use only published content and make no runtime AI calls.
  3. Mastery, due dates, and saved words are private learner data stored outside the package. New synchronized fields are added in `LearnCI_Backend` with owner-only access.
  4. Bundled decks keep working unchanged.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| [`Story ab00bc-2.1`](./stories/STORY-ab00bc-0002.0001-STORY-FLASHCARD-DECKS.md) | Story Flashcard Decks | ✅ Completed | [`STORY-ab00bc-0002.0001`](./stories/STORY-ab00bc-0002.0001-STORY-FLASHCARD-DECKS.md) |
| [`Story ab00bc-2.2`](./stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md) | Save Words & Sentences from Stories | ✅ Completed | [`STORY-ab00bc-0002.0002`](./stories/STORY-ab00bc-0002.0002-SAVE-STORY-WORDS.md) |
| [`Story ab00bc-2.3`](./stories/STORY-ab00bc-0002.0003-SPACED-REVIEW-SCHEDULE.md) | Spaced Review Schedule | 🟪 Close-out | [`STORY-ab00bc-0002.0003`](./stories/STORY-ab00bc-0002.0003-SPACED-REVIEW-SCHEDULE.md) |

**Later work, not yet scaffolded**
- **Curated Studio decks**: load decks published by LearnCI Studio's Flashcard Deck Forge (Epic f02a88-7). This needs a Backend table or delivery path, because `DataManager` only discovers decks bundled in the app.
- **Story decks in the deck browser**: list decks from stories the learner has opened under **Input → Flashcards**.
- **Scheduling for bundled decks**: extend the review schedule to bundled deck cards.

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
