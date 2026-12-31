---
id: "EPIC-ab00bc-0010"
title: "Accounts, Profile & Sync"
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

# Epic ab00bc-10 — Accounts, Profile & Sync

> **Category:** Master Backlog & Epic Execution Plan  
> **Status:** 🟦 Planned  
> **Master Epic Backlog:** [`docs/governance/backlog/BACKLOG.md`](../BACKLOG.md)  
> **Living Execution Tracker:** [`docs/governance/STATUS.md`](../../STATUS.md)  
> **Stories Directory:** [`./stories/`](./stories/)

---

## 1. Executive Summary & Goal
Covers the account foundation of the app: email and Google sign-in, password reset, onboarding, profile settings, and synchronization between SwiftData and Supabase.

This feature already ships. The Epic collects future work on accounts, settings, and sync reliability.

---

## 2. Architecture Lineage & Invariants
- **Design Lineage**: [`data-sync.md`](../../../../agent-os/standards/data-sync.md); [`ios-swiftui.md`](../../../../agent-os/standards/ios-swiftui.md); [`auth_flow_documentation.md`](../../../../docs/plans/plans/auth_flow_documentation.md); [`Supabase_Email_Auth_Setup.md`](../../../../docs/guides/Supabase_Email_Auth_Setup.md).
- **Compatibility stance**: follows project phase (`pre-release`). Keep the operator's account and profile.
- **Core Invariants**:
  1. SwiftData is the immediate source of truth for the interface, and sync runs in the background.
  2. DTOs stay separate from SwiftData models.
  3. Local data is scoped to the signed-in user.
  4. Schema changes happen in `LearnCI_Backend`.

---

## 3. Story Breakdown & Acceptance Gates

| Story | Title | Status | Specification |
|---|---|---|---|
| — | No Stories yet | 🟦 Planned | Scaffold with `./govern.py new-story --epic-id ab00bc-10 --slug <slug> --title "<Title>"` |

**Candidate work, not yet scaffolded**
- **Sync isolation**: a failure in an early `SyncManager` step, such as the profile or favorites push, still stops the remaining steps.
- **Development actions**: decide whether the Development section in Profile belongs in release builds.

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
