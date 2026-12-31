"""Structured identities for workspace and shared governance documents."""
from __future__ import annotations

import re
from dataclasses import dataclass
from enum import Enum
from pathlib import Path


class DocumentKind(str, Enum):
    EPIC = "EPIC"
    STORY = "STORY"
    ADR = "ADR"
    PRD = "PRD"
    SPEC = "SPEC"
    UX = "UX"
    HANDOFF = "HANDOFF"
    PR = "PR"
    IDEA = "IDEA"


STORY_TYPES = ("story-spec", "story-issue", "story-bug")


class IdentityMatch(str, Enum):
    SAME_WORKSPACE_ID = "same_workspace_id"
    SAME_DOCUMENT_CANDIDATE = "same_document_candidate"
    NUMBER_COLLISION = "number_collision"
    DIFFERENT_DOCUMENT = "different_document"
    AMBIGUOUS = "ambiguous"


_WORKSPACE = re.compile(r"^[0-9a-f]{6}$", re.I)
_STORY = re.compile(
    r"^(?:STORY[- ]?)?(?:(?P<workspace>[0-9a-f]{6})-)?"
    r"(?P<epic>\d+)\.(?P<story>\d+)(?:-(?P<slug>.+))?$", re.I
)
_EPIC_REF = re.compile(
    r"^(?:EPIC-)?(?:(?P<workspace>[0-9a-f]{6})-)?(?P<sequence>\d+)"
    r"(?:-(?P<slug>.+))?$", re.I
)
_SIMPLE = re.compile(
    r"^(?P<kind>EPIC|ADR|PRD|SPEC|UX|HANDOFF|PR|IDEA)-"
    r"(?:(?P<workspace>[0-9a-f]{6})-)?(?P<sequence>\d+)"
    r"(?:-(?P<slug>.+))?$", re.I
)


@dataclass(frozen=True)
class DocumentIdentity:
    """A document's type, own sequence, slug, parent, and workspace provenance.

    Story IDs get their Epic sequence from ``parent`` and their Story sequence
    from ``sequence``. A shared ID omits the workspace token; the originating
    workspace remains available through ``origin_workspace_id``.
    """

    kind: DocumentKind
    sequence: int
    slug: str
    parent: "DocumentIdentity | None" = None
    workspace_id: str | None = None
    origin_workspace_id: str | None = None

    def __post_init__(self) -> None:
        if self.sequence < 0 or self.sequence > 9999:
            raise ValueError("Document sequence must be between 0000 and 9999")
        for label, value in (("workspace_id", self.workspace_id), ("origin_workspace_id", self.origin_workspace_id)):
            if value is not None and not _WORKSPACE.fullmatch(value):
                raise ValueError(f"{label} must be a six-character hexadecimal workspace ID")
        if self.kind is DocumentKind.STORY:
            if self.parent is not None and self.parent.kind is not DocumentKind.EPIC:
                raise ValueError("A Story parent must be an Epic identity")
            if self.parent is None:
                raise ValueError("A Story identity requires its parent Epic identity")
            if (self.workspace_id and self.parent.workspace_id
                    and self.workspace_id.lower() != self.parent.workspace_id.lower()):
                raise ValueError("Story and parent Epic workspace IDs must match")
        elif self.parent is not None:
            raise ValueError(f"{self.kind.value} identities do not accept a parent")

    @classmethod
    def parse(cls, value: str, *, slug: str | None = None,
              parent: "DocumentIdentity | None" = None,
              origin_workspace_id: str | None = None) -> "DocumentIdentity":
        """Parse a canonical/shared ID, workspace ID, or supported filename stem."""
        raw = Path(str(value).strip()).name
        if raw.lower().endswith(".md"):
            raw = raw[:-3]
        story = _STORY.fullmatch(raw)
        if story:
            ws = story.group("workspace")
            epic_num = int(story.group("epic"))
            story_num = int(story.group("story"))
            suffix_slug = story.group("slug")
            if parent is None:
                parent = cls(DocumentKind.EPIC, epic_num, "", workspace_id=ws,
                             origin_workspace_id=origin_workspace_id)
            elif parent.sequence != epic_num:
                raise ValueError("Story ID Epic sequence does not match its parent identity")
            return cls(DocumentKind.STORY, story_num, slug if slug is not None else (suffix_slug or ""),
                       parent=parent, workspace_id=ws,
                       origin_workspace_id=origin_workspace_id)
        epic = _EPIC_REF.fullmatch(raw)
        if epic:
            return cls(DocumentKind.EPIC, int(epic.group("sequence")),
                       slug if slug is not None else (epic.group("slug") or ""),
                       workspace_id=epic.group("workspace"),
                       origin_workspace_id=origin_workspace_id)
        simple = _SIMPLE.fullmatch(raw)
        if simple:
            return cls(DocumentKind(simple.group("kind").upper()), int(simple.group("sequence")),
                       slug if slug is not None else (simple.group("slug") or ""),
                       workspace_id=simple.group("workspace"),
                       origin_workspace_id=origin_workspace_id)
        raise ValueError(f"Unrecognized document identity: {value}")

    @property
    def epic_sequence(self) -> int | None:
        return self.parent.sequence if self.kind is DocumentKind.STORY and self.parent else None

    @property
    def effective_workspace_id(self) -> str | None:
        return self.workspace_id or (self.parent.workspace_id if self.parent else None)

    def _coordinate(self) -> tuple[str, int, int | None]:
        return (self.kind.value, self.parent.sequence if self.parent else self.sequence,
                self.sequence if self.kind is DocumentKind.STORY else None)

    def to_workspace_id(self, workspace_id: str | None = None) -> str:
        ws = workspace_id or self.effective_workspace_id or self.origin_workspace_id
        if not ws or not _WORKSPACE.fullmatch(ws):
            raise ValueError("A workspace ID is required to render a workspace-qualified document ID")
        return self._render(ws.lower())

    def to_shared_id(self) -> str:
        return self._render(None)

    def _render(self, workspace_id: str | None) -> str:
        if self.kind is DocumentKind.STORY:
            prefix = f"STORY-{workspace_id + '-' if workspace_id else ''}{self.parent.sequence:04d}.{self.sequence:04d}"
        else:
            prefix = f"{self.kind.value}-{workspace_id + '-' if workspace_id else ''}{self.sequence:04d}"
        return prefix

    def to_filename(self, *, workspace: bool = True) -> str:
        identity = self.to_workspace_id() if workspace else self.to_shared_id()
        slug = self.slug.upper() if self.kind in {DocumentKind.EPIC, DocumentKind.STORY} else self.slug.lower()
        return f"{identity}-{slug}.md" if slug else f"{identity}.md"

    def same_workspace_id(self, other: "DocumentIdentity") -> bool:
        return self._coordinate() == other._coordinate() and self.effective_workspace_id is not None and self.effective_workspace_id == other.effective_workspace_id

    def same_shared_number(self, other: "DocumentIdentity") -> bool:
        return self._coordinate() == other._coordinate()

    def compare(self, other: "DocumentIdentity") -> IdentityMatch:
        if not self.same_shared_number(other):
            return IdentityMatch.DIFFERENT_DOCUMENT
        a_origin = self.origin_workspace_id or self.effective_workspace_id
        b_origin = other.origin_workspace_id or other.effective_workspace_id
        if a_origin and b_origin:
            if a_origin.lower() == b_origin.lower():
                return IdentityMatch.SAME_WORKSPACE_ID
            return IdentityMatch.NUMBER_COLLISION
        if self.slug and other.slug:
            if self.slug.casefold() == other.slug.casefold():
                return IdentityMatch.SAME_DOCUMENT_CANDIDATE
            return IdentityMatch.AMBIGUOUS
        return IdentityMatch.AMBIGUOUS

    def with_sequence(self, sequence: int) -> "DocumentIdentity":
        return DocumentIdentity(self.kind, sequence, self.slug, self.parent,
                                self.workspace_id, self.origin_workspace_id)


def resolve_document_collision(local: DocumentIdentity, incoming: DocumentIdentity,
                               occupied_sequences: set[int]) -> DocumentIdentity:
    """Return the local identity advanced past a proven same-kind collision.

    Same-origin documents and likely matches are preserved. Ambiguous provenance
    fails closed. Different-origin documents with matching shared coordinates
    allocate max-plus-one within that kind's sequence scope.
    """
    if local.kind is not incoming.kind:
        raise ValueError("Document collision resolution requires matching document kinds")
    match = local.compare(incoming)
    if match in {IdentityMatch.SAME_WORKSPACE_ID, IdentityMatch.SAME_DOCUMENT_CANDIDATE}:
        return local
    if match is IdentityMatch.AMBIGUOUS:
        raise ValueError("Document identity is ambiguous; verify origin workspace and slug before resolving")
    if match is not IdentityMatch.NUMBER_COLLISION:
        return local
    next_sequence = max(occupied_sequences | {local.sequence, incoming.sequence}, default=0) + 1
    if next_sequence > 9999:
        raise ValueError(f"No {local.kind.value} sequence remains in this scope")
    return local.with_sequence(next_sequence)
