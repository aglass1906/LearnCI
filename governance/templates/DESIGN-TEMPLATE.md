# Design Rules

> **Read this before creating or changing any page, screen or component.** Follow it. Add a Decision Log entry only for a reusable, project-wide UI rule that is not already covered here; keep feature-specific choices and rationale in the Story or relevant design spec.
> Long-form, per-feature design lives in `docs/governance/design-specs/`; this file is the short rulebook those specs obey.
> **Every line must change what an assistant builds.** Write rules it can check against the finished page, such as "no hex values inside components" or "nothing below 0.875rem", not preferences such as "keep colors consistent". Delete any line you could not verify.
> Projects with no UI may leave this file as a stub.

---

## 1. Principles
- [3-5 short rules that settle arguments and can be checked, e.g. "Dense over decorative", "One primary action per screen", "Never hide state"]

---

## 2. Layout
- **Grid and spacing scale**: [e.g. 4px base unit; spacing steps 4/8/12/16/24/32; no one-off values]
- **Page skeletons**: [name each page type and its regions, e.g. List page = header + filter bar + table; Detail page = header + summary + tabs; Form page = header + single column form + sticky action bar]
- **When to use which page type**: [e.g. managing many records -> List page; one record -> Detail page; creating or editing -> dedicated Form page, not an inline row editor]
- **Breakpoints**: [e.g. compact < 640, regular 640-1024, wide > 1024, and what changes at each]

---

## 3. Navigation and Information Architecture
- [Where primary navigation lives, how deep it may go, naming rules for sections, how a user gets back]

---

## 4. Components and Patterns
- **Reuse before inventing**: use an existing shared component before building a new one. Shared components live in: [path or module]
- **Management screen**: [e.g. compact list or table, actions on each row, an Add button that opens a dedicated form]
- **Other recurring patterns**: [confirmations, search and filter, bulk actions, pagination]

---

## 5. Visual Tokens
- **Colour**: [semantic names and values, e.g. surface, text, accent, danger; and the rule for using them, e.g. "tokens only, no literal colours inside components"]
- **Type**: [families, sizes, weights]
- **Radius and elevation**: [values]
- **Dark mode**: [supported or not, and how tokens switch]

---

## 6. Content and Microcopy
- [Tone, capitalisation, button labels (verb + object), error message shape, date and number formats]

---

## 7. States
- **Empty**: [what an empty list or first-run view shows and offers]
- **Loading**: [skeleton or spinner rule, when each applies]
- **Error**: [where errors appear, how a retry is offered]
- **Interactive elements**: [which states every button, link and input must have, e.g. hover, focus, disabled and loading; and that every list has an empty state and an error state]

---

## 8. Accessibility Minimums
- [e.g. keyboard reachable, visible focus, text contrast at least 4.5:1, labels on every control, no information carried by colour alone]

---

## 9. Do and Do Not
| Do | Do not |
|---|---|
| Open the page and compare it to this file before calling UI work done | Report UI work as done from the code alone |
| [Concrete example of the right pattern] | [Concrete example of the pattern to avoid] |

---

## 10. Decision Log
> Use this log sparingly for decisions that establish reusable, project-wide UI rules. Put feature-specific behavior, screen details, and rationale in the relevant Story or design spec. Once a decision is captured as a rule above, remove its log entry. Use one ordering consistently.

- YYYY-MM-DD: [Decision and the reason, in one line]

---

## 11. If Unsure, Ask
If a page or component is not covered by these rules, do not invent a new look. Pick the closest existing pattern and document feature-specific choices in the Story or relevant design spec. Promote a choice to `DESIGN.md` only if it should guide future UI across the project. If two patterns fit equally, ask the operator.
