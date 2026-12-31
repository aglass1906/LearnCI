---
id: "EPIC-ab00bc-0005"
title: "YouTube & Video"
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

# Epic ab00bc-5 — YouTube & Video

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟦 Planned  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers video input under **Input → YouTube**. Learners connect a Google account to see new videos, subscriptions, and playlists, discover videos for their language and level, and watch in the embedded player in `VideoDetailSheet`. Watch time is logged to activity history and resume positions are kept on the device.

This feature already ships. The Epic collects future work on video discovery and playback.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: [`YOUTUBE_IMPLEMENTATION.md`](../../../../docs/plans/plans/YOUTUBE_IMPLEMENTATION.md); [`youtube_new_videos_algorithm.md`](../../../../docs/architecture/youtube_new_videos_algorithm.md); [`youtube_study_mode_plan.md`](../../../../docs/plans/plans/youtube_study_mode_plan.md).
- **Compatibility stance**: follows project phase (`pre-release`).
- **Core Invariants**:
  1. `YouTubeManager` owns YouTube API access and caching. `YOUTUBE_API_KEY` stays in the uncommitted `Config/Secrets.xcconfig`.
  2. Watching a video does not add it to study. Resume state lives in `MediaPlaybackState`, separate from `MediaStudyState`.
  3. Block-by-block study behavior belongs to Epic ab00bc-6.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| — | No Stories yet | 🟦 Planned | Scaffold with `./govern.py new-story --epic-id ab00bc-5 --slug <slug> --title "<Title>"` |

**Candidate work, not yet scaffolded**
- **Story videos**: play optional videos that LearnCI Studio's video compositor (Epic f02a88-6) may link to a story revision.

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
