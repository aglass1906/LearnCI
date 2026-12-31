---
id: "EPIC-ab00bc-0004"
title: "Podcasts"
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

# Epic ab00bc-4 — Podcasts

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟨 In Progress  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers audio listening in episode form. Under **Input → Podcasts**, learners find RSS shows through iTunes search, follow them, and listen in `PodcastPlayerView` or in a timed session. Shows and episode progress sync through `podcast_shows` and `podcast_episodes`.

Every published story also carries an in-app `podcast` playlist. The planned Stories let learners listen to that playlist episode by episode and find story audio alongside their podcasts.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: the "Client consumption and learning reuse" section of `SPEC-f02a88-0001` in `LearnCI_Mac`; `LearnCI_Contracts` RFC-001; [`podcast_study_mode_plan.md`](../../../../docs/plans/plans/podcast_study_mode_plan.md); [`CarPlay_Implementation_Plan.md`](../../../../docs/Implementation_Plans/CarPlay_Implementation_Plan.md).
- **Compatibility stance**: follows project phase (`pre-release`). Keep the operator's followed shows and episode progress.
- **Core Invariants**:
  1. Story episodes are read from the published package and are never written to `PodcastShow`, `PodcastEpisode`, or their Backend tables.
  2. Story episodes play through the story playback controller from Story ab00bc-1.1 and use only published audio, text, and translations.
  3. Only one audio source plays at a time.
  4. Story podcasts stay inside the app. External RSS distribution is outside the contract.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| [`Story ab00bc-4.1`](./stories/STORY-ab00bc-0004.0001-STORY-PODCAST-EPISODES.md) | Story Podcast Episodes | ✅ Completed | [`STORY-ab00bc-0004.0001`](./stories/STORY-ab00bc-0004.0001-STORY-PODCAST-EPISODES.md) |
| [`Story ab00bc-4.2`](./stories/STORY-ab00bc-0004.0002-STORY-AUDIO-IN-PODCASTS.md) | Story Audio in the Podcasts Library | 🟦 Planned | [`STORY-ab00bc-0004.0002`](./stories/STORY-ab00bc-0004.0002-STORY-AUDIO-IN-PODCASTS.md) |

**Later work, not yet scaffolded**
- **Resume story episodes**: share the saved listening position once Epic ab00bc-1 adds saved progress.
- **Long-episode transcription**: transcribe RSS episodes longer than 15 minutes incrementally.
- **Study in timed sessions**: offer study mode inside `PodcastSessionView`.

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
