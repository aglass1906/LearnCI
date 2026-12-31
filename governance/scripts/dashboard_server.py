#!/usr/bin/env python3
"""Serve the status dashboard locally with edit controls (Story 1.29, ADR 0018).

`./govern.py dashboard-edit` starts this on 127.0.0.1 only. The page it serves carries a per-run token and
the edit controls; every edit is a POST that calls scripts/governance_edit.py, the only writer.
Opened as a plain file the dashboard has no controls and cannot write. Never commits or pushes and
writes only under docs/ and .governance. Ctrl-C stops it. Standard library only.
"""
from __future__ import annotations

import argparse
import json
import mimetypes
import secrets
import sys
import threading
import webbrowser
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlparse

import generate_status_dashboard as gsd
import governance_edit as ge
import governance_stamp

MAX_BODY = 64 * 1024

# verb -> (function, body fields in call order). Each field is optional unless the function needs it.
ENDPOINTS = {
    "story-status": (ge.set_story_status, ("story", "status")),
    "story-verify": (ge.verify_story, ("story", "by", "outcome")),
    "story-complete": (ge.complete_story, ("story", "integration_commit", "checks", "merge_authorized_by", "integration_mode", "integration_evidence")),
    "story-deps": (ge.set_story_deps, ("story", "depends_on")),
    "story-release": (ge.set_story_release, ("story", "release")),
    "story-rank": (ge.set_story_rank, ("story", "rank")),
    "story-tracking": (ge.set_story_tracking, ("story", "branch", "target_branch", "review_url")),
    "epic": (ge.set_epic, ("epic", "horizon")),
    "epic-override": (ge.set_epic_override, ("epic", "status")),
    "spec-status": (ge.set_spec_status, ("spec", "status")),
    "adr-status": (ge.set_adr_status, ("adr", "status")),
    "idea-status": (ge.set_idea_status, ("idea", "status")),
    "release": (ge.set_release, ("id", "name", "timeframe", "goal", "target_branch")),
    "release-settings": (ge.set_release_settings, ("active_release", "default_target_branch")),
    "project-name": (ge.set_project_name, ("name",)),
    "feature-branches": (ge.set_feature_branches, ("enabled",)),
}


def inject_token(html: str, token: str) -> str:
    """Add the edit-mode marker right after <body> so the page script can find it."""
    marker = f"<script>window.GOV_EDIT={json.dumps({'token': token})};</script>"
    return html.replace("<body>", "<body>" + marker, 1)


def make_handler(token: str, docs_dir: Path, port_ref: list[int]):
    docs_root = docs_dir.resolve()

    class Handler(BaseHTTPRequestHandler):
        server_version = "GovernanceDashboard/1"

        def log_message(self, fmt, *args):  # keep the terminal quiet
            return

        def _allowed_host(self) -> bool:
            host = (self.headers.get("Host") or "").lower()
            return host in {f"127.0.0.1:{port_ref[0]}", f"localhost:{port_ref[0]}"}

        def _send(self, status: int, body: bytes, ctype: str) -> None:
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def _json(self, status: int, payload: dict) -> None:
            self._send(status, json.dumps(payload).encode("utf-8"), "application/json")

        def do_GET(self):
            if not self._allowed_host():
                return self._json(HTTPStatus.FORBIDDEN, {"ok": False, "error": "bad host"})
            path = unquote(urlparse(self.path).path)
            if path in ("/", "/index.html", "/dashboard/status-dashboard.html"):
                html = (docs_root / "dashboard" / "status-dashboard.html").read_text(encoding="utf-8")
                return self._send(HTTPStatus.OK, inject_token(html.replace('<base href="../">', '<base href="/">'), token).encode("utf-8"), "text/html; charset=utf-8")
            target = (docs_root / path.lstrip("/")).resolve()
            if docs_root not in target.parents or not target.is_file():
                return self._json(HTTPStatus.NOT_FOUND, {"ok": False, "error": "not found"})
            ctype = mimetypes.guess_type(target.name)[0] or "text/plain"
            self._send(HTTPStatus.OK, target.read_bytes(), ctype if ctype.startswith("image/") else "text/plain; charset=utf-8")

        def do_POST(self):
            if not self._allowed_host():
                return self._json(HTTPStatus.FORBIDDEN, {"ok": False, "error": "bad host"})
            origin = self.headers.get("Origin")
            if origin and origin not in {f"http://127.0.0.1:{port_ref[0]}", f"http://localhost:{port_ref[0]}"}:
                return self._json(HTTPStatus.FORBIDDEN, {"ok": False, "error": "bad origin"})
            if not secrets.compare_digest(self.headers.get("X-Governance-Token", "").encode("utf-8"), token.encode("utf-8")):
                return self._json(HTTPStatus.FORBIDDEN, {"ok": False, "error": "missing or wrong token"})
            route = urlparse(self.path).path
            verb = route[len("/api/"):] if route.startswith("/api/") else ""
            if verb not in ENDPOINTS:
                return self._json(HTTPStatus.NOT_FOUND, {"ok": False, "error": "unknown edit"})
            try:
                length = int(self.headers.get("Content-Length") or 0)
                if length > MAX_BODY:
                    return self._json(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, {"ok": False, "error": "body too large"})
                body = json.loads(self.rfile.read(length) or b"{}")
                if not isinstance(body, dict):
                    raise ValueError("body must be a JSON object")
            except (ValueError, json.JSONDecodeError) as e:
                return self._json(HTTPStatus.BAD_REQUEST, {"ok": False, "error": f"bad request: {e}"})
            func, fields = ENDPOINTS[verb]
            args = [body.get(f) for f in fields]
            args = [a if (a is None or isinstance(a, str)) else str(a) for a in args]
            try:
                message = func(*args)
            except ge.EditError as e:
                return self._json(HTTPStatus.UNPROCESSABLE_ENTITY, {"ok": False, "error": str(e)})
            self._json(HTTPStatus.OK, {"ok": True, "message": message})

    return Handler


def make_server(port: int = 0, docs_dir: Path | None = None, token: str | None = None) -> tuple[ThreadingHTTPServer, str]:
    token = token or secrets.token_urlsafe(24)
    docs_dir = docs_dir or gsd.PATHS.docs
    port_ref = [port]
    server = ThreadingHTTPServer(("127.0.0.1", port), make_handler(token, docs_dir, port_ref))
    port_ref[0] = server.server_address[1]
    return server, token


def resolve_port(cli_port: int | None, root: Path | None = None) -> int:
    """--port, else `dashboard_port:` in .governance, else 0 (a free port)."""
    if cli_port is not None:
        return cli_port
    raw = governance_stamp.read_stamp(root or gsd.REPO_ROOT).get("dashboard_port", "")
    if not raw:
        return 0
    if not raw.isdigit() or not 1 <= int(raw) <= 65535:
        raise ValueError(f".governance dashboard_port must be a port number (1-65535), got '{raw}'")
    return int(raw)


def main() -> int:
    ap = argparse.ArgumentParser(description="Serve the dashboard locally with edit controls (127.0.0.1 only).")
    ap.add_argument("--port", type=int, default=None, help="Port to listen on (default: dashboard_port in .governance, else a free port).")
    ap.add_argument("--no-open", action="store_true", help="Do not open the browser.")
    args = ap.parse_args()
    if not (gsd.PATHS.docs / "dashboard" / "status-dashboard.html").exists():
        print("docs/dashboard/status-dashboard.html is missing; run './govern.py dashboard' first.", file=sys.stderr)
        return 1
    try:
        port = resolve_port(args.port)
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 1
    try:
        server, token = make_server(port)
    except OSError as e:
        print(f"Cannot start on port {port}: {e}", file=sys.stderr)
        return 1
    url = f"http://127.0.0.1:{server.server_address[1]}/"
    print(f"Dashboard with edit controls: {url}", flush=True)
    print("Edits write to docs/ and .governance only and are never committed. Ctrl-C to stop.", flush=True)
    if not args.no_open:
        threading.Timer(0.3, lambda: webbrowser.open(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
