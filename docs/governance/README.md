# LearnCI iOS — Documentation Map & Master Hub

> **Quick Links:**
> - Living Roadmap Status & Checklist: [`STATUS.md`](./STATUS.md)
> - Interactive Visual Dashboard: [`status-dashboard.html`](./dashboard/status-dashboard.html)
> - AI Assistant Operating Guide: [`../AGENTS.md`](../AGENTS.md)
> - Fresh Install & Project Startup: [`user-guides/FRESH-INSTALL-STARTUP-GUIDE.md`](./user-guides/FRESH-INSTALL-STARTUP-GUIDE.md)
> - Starter Engineering Templates: [`../../governance/templates/`](../../governance/templates/)

---

## 📁 Documentation Taxonomy & Category Indices

To maintain clarity and prevent merge contention across parallel AI coding sessions, the LearnCI iOS documentation tree is organized into dedicated categorical directories, each maintaining its own scoped index:

| Directory | Index | Scope & Purpose | Document Lifecycle |
|---|---|---|---|
| [`ideas/`](ideas/) | [`ideas/README.md`](ideas/README.md) | **Idea Scratchpad & Early Explorations**<br>Back-of-napkin concepts, rough sketches, and open questions not yet ready for PRDs or Epics. | **Idea Scratchpad**<br>Draft, exploring, graduated, parked, or discarded |
| [`product/`](product/) | [`product/README.md`](product/README.md) | **Product Requirements & Strategy**<br>PRDs, MVP specifications, persona definitions, and business requirements. | **Living Product Specs**<br>Feature requirements & scope gates |
| [`backlog/`](backlog/) | [`backlog/README.md`](backlog/README.md) | **Epic Execution Plans & Backlog Stories**<br>Delivery sequence, platform capabilities, and machine-readable Story specifications. | **Backlog**<br>Active goals and epic execution plans |
| [`architecture/`](architecture/) | [`architecture/README.md`](architecture/README.md) | **Core Living Specifications**<br>System topology, data models, protocols, and security boundaries. | **Living**<br>Updated as code and architecture evolve |
| [`design-specs/`](design-specs/) | [`design-specs/README.md`](design-specs/README.md) | **Feature Design Specifications**<br>UX interaction flows, deep technical walkthroughs, UI layout plans, and component specs. | **Design Spec**<br>Feature and subsystem reference |
| [`adr/`](adr/) | [`adr/README.md`](adr/README.md) | **Architecture Decision Records**<br>Formal log of technical choices, design trade-offs, and architectural invariants. | **Immutable ADR**<br>Append-only decision log |
| [`history/`](history/) | [`history/README.md`](history/README.md) | **Historical Archives & Handoffs**<br>Milestone handoffs, canary test evidence, completion audits, and operator runbooks. | **Archived**<br>Read-only milestone records |
| [`user-guides/`](user-guides/) | [`user-guides/README.md`](user-guides/README.md) | **User & Developer Guides**<br>Task-oriented operational guides for operators and engineers. | **Living**<br>Matches current production behavior |
| [`Engine templates`](../../governance/templates) | [`Template index`](../../governance/templatesREADME.md) | **Starter Engineering Templates**<br>Canonical templates for PRDs, Epics, Stories, ADRs, Design Specs, and Handoffs. | **Living Standards**<br>Starter templates for new docs |

---

## 🧭 Navigation & AI Contributor Protocol

All AI coding assistants contributing to LearnCI iOS must adhere to the folder-level index governance in [`../AGENTS.md`](../AGENTS.md):
* **Placement**: Place new documents inside their appropriate categorical directory (`ideas/`, `product/`, `backlog/`, `architecture/`, `design-specs/`, `adr/`, `history/`, or `user-guides/`).
* **Registration**: When creating or updating a document, update the corresponding `README.md` index inside that specific directory.
* **Prohibition**: Never place new standalone documentation files in the repository root or directly in `docs/` (except the generated `STATUS.md`).
