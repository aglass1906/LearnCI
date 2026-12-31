---
id: "EPIC-ab00bc-0001"
title: "Published Story V1 on iOS"
type: "epic-plan"
status: "in_progress"
created: "2026-12-30"
updated: "2026-12-30"
surfaces:
  - ios
stories_total: 2
stories_done: 0
origin_workspace_id: "ab00bc"
horizon: "now"
---

# Epic ab00bc-1 — Published Story V1 on iOS

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟨 In Progress  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Replace the legacy story layer in the LearnCI iOS app with stories published from LearnCI Studio as `PublishedStoryPackageV1`. The current readers depend on the old chapter format and cannot load Studio stories.

The first Story delivers browsing, reading, and listening, and the second adds chapter comprehension quizzes. Later Stories add dedicated book-type readers and saved progress. Flashcards, games, podcast episodes, study, and CarPlay for published stories are planned in their own Epics.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: The format is defined by `LearnCI_Contracts` (`schemas/published-story/v1/schema.json`, RFC-001, and `docs/compatibility_policy.md`). Planned client behavior comes from the "Client consumption and learning reuse" section of `SPEC-f02a88-0001` in `LearnCI_Mac`. Storage and media paths follow the live publish mapping shipped in LearnCI Studio Story 3.13. This Epic supersedes [`Published_Story_V1_iOS_Client_Plan.md`](../../../Implementation_Plans/Published_Story_V1_iOS_Client_Plan.md), which assumed a legacy fallback.
- **Compatibility stance**: follows project phase (`pre-release`). The operator is retiring the legacy story clients, so `PublishedStoryPackageV1` replaces the old story format with no fallback.
- **Core Invariants**:
  1. Learner story content comes only from `stories.published_package_json`. The client never reads `story_pipeline`.
  2. One adapter per client loads, validates, and resolves packages for every feature.
  3. Durable references use the published row ID and the package's opaque IDs, never array positions.
  4. Story features make no runtime AI calls. Learner progress is private and stored outside the package.
  5. Schema changes happen in `LearnCI_Contracts` and database changes in `LearnCI_Backend`.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| [`Story ab00bc-1.1`](./stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md) | Live Story Library, Reader & Listening | 🟧 In Review | [`STORY-ab00bc-0001.0001`](./stories/STORY-ab00bc-0001.0001-LIVE-STORY-LIBRARY-READER.md) |
| [`Story ab00bc-1.2`](./stories/STORY-ab00bc-0001.0002-CHAPTER-COMPREHENSION-QUIZZES.md) | Chapter Comprehension Quizzes | 🟦 Planned | [`STORY-ab00bc-0001.0002`](./stories/STORY-ab00bc-0001.0002-CHAPTER-COMPREHENSION-QUIZZES.md) |

**Later work, not yet scaffolded**
- **Book-type readers**: dedicated presentations for Comic Book, Picture Book, Dialog Story, and Interactive Story. The first-release set of book types is still undecided.
- **Saved progress**: saved reading and listening position, including revision handling. Needs owner-only learner-state fields from `LearnCI_Backend`.

**Related work in other Epics**
- Flashcards, saved words, and review scheduling: [Epic ab00bc-2 — Flashcards & Review](../epic-ab00bc-0002-flashcards-review/EPIC-ab00bc-0002-FLASHCARDS-REVIEW.md).
- Exercises derived from the published package: [Epic ab00bc-3 — Vocabulary Games](../epic-ab00bc-0003-vocabulary-games/EPIC-ab00bc-0003-VOCABULARY-GAMES.md).
- The story podcast playlist: [Epic ab00bc-4 — Podcasts](../epic-ab00bc-0004-podcasts/EPIC-ab00bc-0004-PODCASTS.md).
- Scene study, grammar review, and dialogue practice: [Epic ab00bc-6 — Guided Study](../epic-ab00bc-0006-guided-study/EPIC-ab00bc-0006-GUIDED-STUDY.md).
- CarPlay browsing and full-story downloads: [Epic ab00bc-9 — Shared Playback & CarPlay](../epic-ab00bc-0009-playback-carplay/EPIC-ab00bc-0009-PLAYBACK-CARPLAY.md).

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

The target branch is unset because current iOS work is on `claude/dreamy-goldberg-wj5h22`, ahead of `main`. Set it with `./govern.py set-release --id R1 --target-branch <branch>` before completing a Story.
