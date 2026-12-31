"""Explicit, hash-guarded governance relocation transactions."""
from __future__ import annotations
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import shutil
import shlex
import tempfile
from urllib.parse import quote, unquote
from dataclasses import dataclass

sys.dont_write_bytecode = True

from governance_paths import GovernancePaths, repository_root
from workspace_ids import get_workspace_id, initialize_workspace_id, remove_workspace_id

JOURNAL = '.governance-directory-transaction.json'

_OS_METADATA_NAMES = {
    '.ds_store', '.appledouble', '.lsoverride',
    'thumbs.db', 'ehthumbs.db', 'desktop.ini',
    '.directory',
}
_OS_METADATA_PREFIXES = ('._', '.nfs')
_OS_METADATA_DIRECTORIES = {
    '.appledouble', '.fseventsd', '.trashes', '$recycle.bin',
    'system volume information', 'lost+found',
}


def is_os_metadata(path: Path) -> bool:
    """Identify common macOS, Windows, and Linux filesystem metadata artifacts."""
    name = path.name.casefold()
    if name in _OS_METADATA_NAMES or name.startswith(_OS_METADATA_PREFIXES):
        return True
    return any(
        part.casefold() in _OS_METADATA_DIRECTORIES or part.casefold().startswith('.trash-')
        for part in path.parts
    )


@dataclass(frozen=True)
class LegacyPaths:
    root: Path
    docs: Path
    scripts: Path

    @property
    def engine(self):
        return self.scripts.parent if self.scripts.parent != self.root else self.scripts

    def destination(self, canonical):
        head, sep, rest = canonical.partition('/')
        if head == 'engine' and sep:
            if rest.startswith('scripts/'):
                return self.scripts / rest[len('scripts/'):]
            if rest.startswith('templates/'):
                return self.docs / rest
            if rest.startswith('dashboard/'):
                return self.docs / 'dashboard' / rest[len('dashboard/'):]
            if rest.startswith('guides/'):
                name = rest[len('guides/'):]
                if name == '15-DOCUMENTATION-AND-PLANNING-GOVERNANCE.md':
                    return self.docs / 'architecture' / name
                return self.docs / 'user-guides' / name
        if head == 'docs' and sep:
            return self.docs / rest
        return self.root / canonical


def migration_paths(root):
    stamp = root / '.governance'
    values = {}
    if stamp.exists():
        for line in stamp.read_text(encoding='utf-8').splitlines():
            key, sep, value = line.partition(':')
            if sep:
                values[key.strip()] = value.strip()
    if {'docs_dir', 'scripts_dir'} <= values.keys() and not {'engine_dir', 'project_docs_dir'} <= values.keys():
        return LegacyPaths(root.resolve(), (root / values['docs_dir']).resolve(), (root / values['scripts_dir']).resolve())
    return GovernancePaths.load(root, defaults_for_missing={'engine_dir': 'governance', 'project_docs_dir': 'docs/governance'})


def digest(data):
    return hashlib.sha256(data).hexdigest()


def path_exists(path):
    """Filesystem probes are advisory; long inline examples can exceed OS path limits."""
    try:
        return path.exists()
    except OSError:
        return False


def decode_document(path: Path, data: bytes) -> str:
    try:
        return data.decode('utf-8')
    except UnicodeDecodeError as error:
        raise ValueError(f'Cannot decode document file {path}: {error}') from error


def snapshot(path):
    if path.is_symlink():
        raise ValueError(f'Symlink file cannot be migrated: {path}')
    return base64.b64encode(path.read_bytes()).decode() if path.exists() else None


def save(path, data):
    """Atomic durable journal publication before each filesystem operation."""
    with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=path.parent, prefix='.governance-journal-', delete=False) as stream:
        temporary = Path(stream.name)
        json.dump(data, stream, indent=2, sort_keys=True)
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(temporary, path)
    fd = os.open(path.parent, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def rewrite(text, old_file, new_file, moves, root):
    """Rewrite Markdown destinations and typed frontmatter; leave evidence prose alone."""
    def target(raw, relative=False):
        had_dot_prefix = relative and raw.strip('<>').startswith("./")
        suffix = ''
        for delimiter in ('#', '?'):
            if delimiter in raw:
                raw, tail = raw.split(delimiter, 1)
                suffix = delimiter + tail
                break
        raw = unquote(raw.strip('<>')) if relative else raw
        try:
            candidate = (old_file.parent / raw).resolve() if relative else root / raw
        except OSError:
            return raw + suffix
        dest = moves.get(candidate)
        if dest is None and not relative and not path_exists(candidate):
            for canonical in ('docs', 'scripts', 'engine'):
                prefix = canonical + '/'
                mapped_root = moves.get(root / canonical)
                if mapped_root is not None and raw.startswith(prefix):
                    dest = mapped_root / raw[len(prefix):]
                    break
        if dest is None:
            if not relative or not raw or not path_exists(candidate) or not candidate.is_relative_to(root):
                return raw + suffix
            dest = candidate
        value = os.path.relpath(dest, new_file.parent) if relative else dest.relative_to(root).as_posix()
        if had_dot_prefix and relative and value != "." and not value.startswith("../"):
            value = "./" + value
        if relative and raw.endswith('/') and not value.endswith('/'):
            value += '/'
        return (quote(value, safe='/.-_') if relative else value) + suffix
    def command(value):
        try:
            tokens = shlex.split(value)
        except ValueError:
            return value
        if len(tokens) >= 2 and tokens[0] in ('python3', 'python'):
            changed = target(tokens[1])
            if changed != tokens[1]:
                tokens[1] = changed
                return shlex.join(tokens)
        return value
    chunks = re.split(r'(```[^\n]*\n.*?```)', text, flags=re.S)
    for i in range(1, len(chunks), 2):
        if chunks[i].startswith(('```bash', '```sh', '```shell')):
            chunks[i] = '\n'.join(command(line) for line in chunks[i].split('\n'))
    for i in range(0, len(chunks), 2):
        lines = chunks[i].splitlines(keepends=True)
        navigation_group = False
        for index, line in enumerate(lines):
            if line.startswith('> **Quick Links:**'):
                navigation_group = True
            elif not line.lstrip().startswith('>'):
                navigation_group = False
            if line.lstrip().startswith('>') and not navigation_group and not re.match(r'> \*\*[^*\n]+(?::\*\*|\*\*:)', line):
                continue
            line = re.sub(r'`([^`\n]+)`', lambda m: '`' + command(target(m[1])) + '`', line)
            lines[index] = re.sub(r'(?<=\]\()(<[^>]+>|[^\s)]+)(?=\))', lambda m: target(m[1], True), line)
        chunks[i] = ''.join(lines)
    text = ''.join(chunks)
    if text.startswith('---\n'):
        front, sep, body = text[4:].partition('\n---')
        front = re.sub(r'(?m)^(parent_epic|design_spec|prd|target_epic):\s*["\']?([^\n"\']+)["\']?$',
                       lambda m: f'{m[1]}: "{target(m[2])}"' if target(m[2]) != m[2] else m[0], front)
        front = re.sub(r'''(?m)^(\s+-\s+)(["']?)([^\n"']+\.md)\2$''',
                       lambda m: m[1] + '"' + target(m[3]) + '"' if target(m[3]) != m[3] else m[0], front)
        text = '---\n' + front + sep + body
    return text


def plan(root, project_docs=None, engine=None, include=(), exclude=()):
    old = migration_paths(root)
    overrides = {}
    if engine is not None:
        overrides['engine_dir'] = engine
    if project_docs is not None:
        overrides['project_docs_dir'] = project_docs
    new = GovernancePaths.load(root, defaults_for_missing={'engine_dir': 'governance', 'project_docs_dir': 'docs/governance'}, **overrides)
    if old == new:
        return {'operations': [], 'ambiguous': [], 'historical': []}
    import bootstrap_governance as bg
    canonical = {old.destination(p): p for p in bg.CANONICAL_GOVERNANCE_FILES}
    installed = bg.installed_hashes(root)
    moves, ambiguous, historical = {}, [], []
    include, exclude = set(include), set(exclude)
    if include & exclude:
        raise ValueError('Conflicting ownership decisions for: ' + ', '.join(sorted(include & exclude)))
    inventory = set()
    for directory in (old.docs, old.engine):
        if directory.exists():
            inventory.update(directory.rglob('*'))
    inventory = sorted(inventory, key=lambda p: p.as_posix())
    roots_overlap = old.docs == old.engine or old.docs.is_relative_to(old.engine) or old.engine.is_relative_to(old.docs)
    for source in inventory:
            if source.is_dir():
                if source.is_symlink():
                    raise ValueError(f'Symlink directory in inventory: {source}')
                continue
            rel = source.relative_to(root).as_posix()
            if '__pycache__' in source.parts or rel in exclude:
                continue
            if is_os_metadata(source) and rel not in include:
                continue
            if source.is_symlink():
                raise ValueError(f'Symlink file in inventory: {source}')
            content = source.read_bytes()
            identified = bool(re.search(rb'(?m)^type:\s*["\']?(story-(?:spec|issue|bug)|epic-plan|design-spec|adr|prd|handoff|idea)', content))
            generated = (source == old.docs / 'STATUS.md' and b'Generated file' in content) or (source == old.docs / 'dashboard/status-dashboard.html' and b'Status & Architecture Dashboard' in content) or (source == old.docs / 'backlog/ROADMAP.md' and b'<!-- roadmap:generated -->' in content)
            project_release_config = source == old.docs / 'backlog/releases.json'
            index = source.name == 'README.md' and (b'**Index Level:** Subdirectory Index' in content or (source.parent == old.docs and b'Documentation Taxonomy' in content))
            if source not in canonical and not identified and not generated and not project_release_config and not index and rel not in include:
                ambiguous.append(rel)
                continue
            if any(part in {'history', 'archive', 'archives', 'archived'} for part in source.parts) or re.search(rb'(?m)^status:\s*["\']?archived', content):
                historical.append(rel)
            canonical_path = canonical.get(source)
            if canonical_path is not None:
                destination = new.destination(canonical_path)
            elif source.is_relative_to(old.docs):
                destination = new.docs / source.relative_to(old.docs)
            elif source.is_relative_to(old.engine):
                destination = new.engine / source.relative_to(old.engine)
            else:
                ambiguous.append(rel)
                continue
            if destination != source and destination.exists():
                raise ValueError(f'Destination collision for {source}: {destination}; move the conflicting file before applying')
            moves[source] = destination
    known = {p.relative_to(root).as_posix() for p in inventory if p.is_file()}
    if (include | exclude) - known:
        raise ValueError('Ownership decisions name unknown files: ' + ', '.join(sorted((include | exclude) - known)))
    references = dict(moves)
    for source, dest in moves.items():
        source_parent, destination_parent = source.parent, dest.parent
        while source_parent != root and source_parent not in (old.docs, old.engine):
            references[source_parent] = destination_parent
            source_parent, destination_parent = source_parent.parent, destination_parent.parent
    references[old.docs] = new.docs
    if not roots_overlap:
        references[old.engine] = new.engine
    operations = []
    for source, destination in moves.items():
        raw = source.read_bytes()
        rewritten = raw
        if source.suffix == '.md' and source.relative_to(root).as_posix() not in historical:
            rewritten = rewrite(decode_document(source, raw), source, destination, references, root).encode()
        operations.append({'source': source.relative_to(root).as_posix(),
                           'destination': destination.relative_to(root).as_posix(),
                           'before': base64.b64encode(raw).decode(),
                           'after': base64.b64encode(rewritten).decode(),
                           'sha256': digest(raw),
                           'installed_sha256': installed.get(canonical.get(source)),
                           'locally_modified': digest(raw) != installed[canonical[source]] if source in canonical and canonical[source] in installed else None,
                           'ownership': canonical.get(source, 'project release configuration' if project_release_config else 'document identity or explicit inclusion')})
    for source in sorted(old.docs.rglob('*.md')) if old.docs.exists() else []:
        rel = source.relative_to(root).as_posix()
        if source in moves or rel in exclude or any(part in {'history', 'archive', 'archives', 'archived'} for part in source.parts):
            continue
        raw = source.read_bytes()
        if source not in canonical and rel not in include and not re.search(rb'(?m)^type:\s*["\']?(story-(?:spec|issue|bug)|epic-plan|design-spec|adr|prd|handoff|idea)', raw):
            continue
        changed = rewrite(decode_document(source, raw), source, source, references, root).encode()
        if changed != raw:
            rel = source.relative_to(root).as_posix()
            operations.append({'source': rel, 'destination': rel,
                               'before': base64.b64encode(raw).decode(),
                               'after': base64.b64encode(changed).decode(),
                               'ownership': 'structural active reference edits'})
    for name in ('AGENTS.md', 'README.md', 'DESIGN.md'):
        source = root / name
        if source.exists():
            raw = source.read_bytes()
            changed = rewrite(decode_document(source, raw), source, source, references, root).encode()
            if changed != raw:
                operations.append({'source': name, 'destination': name,
                                   'before': base64.b64encode(raw).decode(),
                                   'after': base64.b64encode(changed).decode(),
                                   'ownership': 'structural active reference edits'})
    stamp = root / '.governance' 
    text = stamp.read_text() if stamp.exists() else ''
    text = re.sub(r'(?m)^(?:docs_dir|scripts_dir):.*\n?', '', text)
    for key, value in [('engine_dir', new.engine.relative_to(root).as_posix()), ('project_docs_dir', new.docs.relative_to(root).as_posix())]:
        if re.search(rf'(?m)^{key}:', text):
            text = re.sub(rf'(?m)^{key}:.*$', f'{key}: {value}', text)
        else:
            text = text.rstrip('\n') + f'\n{key}: {value}\n'
    operations.append({'source': '.governance', 'destination': '.governance', 'before': snapshot(stamp),
                       'after': base64.b64encode(text.encode()).decode(), 'ownership': 'configuration publication'})
    return {'operations': operations, 'ambiguous': ambiguous, 'historical': historical, 'state': 'prepared', 'done': []}
def link_resolves(root, stage, target, moved):
    """True when a staged link target exists, including project files the stage does not copy.

    The stage holds only the governance directories, so a link to project code or other files outside them
    is checked against the real project root. Anything the migration moves is only trusted in the stage.
    """
    target = Path(os.path.normpath(target))
    if target.exists():
        return True
    try:
        rel = target.relative_to(stage).as_posix()
    except ValueError:
        return False
    if rel in moved or any(source.startswith(rel.rstrip('/') + '/') for source in moved):
        return False
    return (root / rel).exists()


def validate_staged(root, transaction, lint=False):
    """Build and validate the resulting installation before publishing any project file."""
    with tempfile.TemporaryDirectory(prefix='governance-directory-stage-') as folder:
        stage = Path(folder).resolve()
        paths = migration_paths(root)
        roots = [paths.docs, paths.engine]
        roots = [directory for directory in roots if not any(directory != other and directory.is_relative_to(other) for other in roots)]
        for directory in roots:
            if directory.exists():
                shutil.copytree(directory, stage / directory.relative_to(root), ignore=shutil.ignore_patterns('__pycache__'), symlinks=True)
        for name in ('govern.py', '.governance', 'AGENTS.md', 'README.md', 'DESIGN.md'):
            if (root / name).exists():
                shutil.copy2(root / name, stage / name)
        for op in transaction['operations']:
            destination = stage / op['destination']
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(base64.b64decode(op['after']))
            if op['source'] != op['destination']:
                (stage / op['source']).unlink()
        for command in (['help'], ['sync-docs', '--status', 'all'], ['sync-status'], ['dashboard']):
            result = subprocess.run([sys.executable, str(stage / 'govern.py'), *command], cwd=stage, capture_output=True, text=True)
            if result.returncode:
                raise ValueError(f'Staged validation failed ({command[0]}): {result.stderr} {result.stdout}')
        if lint:
            result = subprocess.run([sys.executable, str(stage / 'govern.py'), 'lint-docs'], cwd=stage, capture_output=True, text=True)
            if result.returncode:
                raise ValueError(f'Staged validation failed (lint-docs): {result.stderr} {result.stdout}')
        moved = {op['source'] for op in transaction['operations'] if op['source'] != op['destination']}
        # Only regressions of previously resolving links are actionable here;
        # pre-existing placeholder and historical links are not migration targets.
        for op in transaction['operations']:
            source = root / op['source']
            destination = stage / op['destination']
            if destination.suffix != '.md' or 'history' in destination.parts or not source.exists():
                continue
            old_links = re.findall(r'\]\((<[^>]+>|[^\s)]+)\)', decode_document(source, source.read_bytes()))
            new_links = re.findall(r'\]\((<[^>]+>|[^\s)]+)\)', decode_document(destination, destination.read_bytes()))
            for before, after in zip(old_links, new_links):
                before, after = (unquote(value.strip('<>').split('#')[0]) for value in (before, after))
                if not before or ':' in before or before.startswith('/'):
                    continue
                if (source.parent / before).exists() and not link_resolves(root, stage, destination.parent / after, moved):
                    raise ValueError(f'Active link regression in {op["destination"]}: {after}')
        # Reconciliation and generated views are part of the reviewed transaction,
        # so rollback restores them together with the document renames.
        by_destination = {op['destination']: op for op in transaction['operations']}
        for staged_file in sorted((stage / paths.docs.relative_to(root)).rglob('*')):
            if not staged_file.is_file() or '__pycache__' in staged_file.parts:
                continue
            relative = staged_file.relative_to(stage).as_posix()
            if relative.endswith('/dashboard/status-dashboard.html'):
                continue  # Dashboard embeds its actual consumer-root paths; rebuild after publication.
            original = root / relative
            data = staged_file.read_bytes()
            if original.is_file() and original.read_bytes() == data:
                continue
            existing = by_destination.get(relative)
            if existing:
                existing['after'] = base64.b64encode(data).decode()
            else:
                transaction['operations'].append({
                    'source': relative, 'destination': relative,
                    'before': snapshot(original), 'after': base64.b64encode(data).decode(),
                    'ownership': 'migration reconciliation and generated view',
                })
        transaction['operations'].sort(key=lambda op: (op['destination'].casefold(), op['source'].casefold()))
        final = GovernancePaths.load(stage)
        operations = {op['destination']: op for op in transaction['operations']}
        for file in final.docs.rglob('*'):
            if not file.is_file() or file.is_symlink():
                continue
            rel = file.relative_to(stage).as_posix()
            if rel.endswith('/dashboard/status-dashboard.html'):
                continue
            encoded = base64.b64encode(file.read_bytes()).decode()
            if rel in operations:
                operations[rel]['after'] = encoded
            elif snapshot(root / rel) != encoded:
                transaction['operations'].insert(-1, {'source': rel, 'destination': rel,
                    'before': snapshot(root / rel), 'after': encoded, 'ownership': 'validated generated view'})
        transaction['operations'] = [op for op in transaction['operations']
            if op['source'] != op['destination'] or op['before'] != op['after']]


def execute(root, transaction, rollback=False, journal_name=JOURNAL):
    journal = root / journal_name
    journal_preexisting = journal.exists()
    workspace_identity = transaction.get('workspace_identity')
    if workspace_identity:
        expected = workspace_identity.get('value')
        before = workspace_identity.get('before')
        if not re.fullmatch(r'[0-9a-f]{6}', str(expected or '')):
            raise ValueError('Invalid workspace identity in migration transaction')
        current = get_workspace_id(root)
        if before is not None and current != before:
            raise ValueError(f'Workspace ID changed during migration: expected {before}, found {current}')
        if before is None and current not in {None, expected}:
            raise ValueError(f'Workspace ID changed during migration: expected {expected}, found {current}')
        if workspace_identity.get('state') == 'present' and current not in {None, expected}:
            raise ValueError(f'Workspace ID changed during migration: expected {expected}, found {current}')
    # Validate all affected files before the first mutation, including recovery.
    for op in transaction['operations']:
        for key in ('source', 'destination'):
            relative = Path(op[key])
            if relative.is_absolute() or '..' in relative.parts or not relative.parts:
                raise ValueError(f'Unsafe transaction path: {op[key]}')
            file = root / relative
            for component in (file, *file.parents):
                if component == root:
                    break
                if component.is_symlink():
                    raise ValueError(f'Symlink in transaction path: {component}')
            ancestor = file.parent
            while not ancestor.exists():
                ancestor = ancestor.parent
            if not ancestor.stat().st_mode & 0o222:
                raise ValueError(f'Directory is not writable: {ancestor}')
            if file.exists() and not file.stat().st_mode & 0o222:
                raise ValueError(f'File is not writable: {file}')
        source, destination = root / op['source'], root / op['destination']
        if source == destination:
            allowed = {op['before'], op['after']}
            if snapshot(source) not in allowed:
                raise ValueError(f'Intervening edit at {source}; preserve the edit elsewhere before recovery')
        else:
            if snapshot(source) not in {None, op['before']} or snapshot(destination) not in {None, op['after']}:
                raise ValueError(f'Intervening edit or collision at {source} / {destination}; preserve it before recovery')
            if not source.exists() and not destination.exists():
                raise ValueError(f'Both transaction copies missing: {source}')
    if journal.is_symlink():
        raise ValueError(f'Transaction journal must not be a symlink: {journal}')
    save(journal, transaction)
    if os.environ.get('GOVERNANCE_MIGRATION_INTERRUPT_AFTER') == 'backup':
        raise RuntimeError('Injected interruption after durable backup; use --resume or --rollback')
    if workspace_identity and workspace_identity.get('before') is None and not rollback:
        prior_state = workspace_identity.get('state')
        workspace_identity['state'] = 'creating'
        save(journal, transaction)
        try:
            created = initialize_workspace_id(root, workspace_identity['value'])
        except (OSError, ValueError):
            if not journal_preexisting and not transaction.get('done'):
                journal.unlink(missing_ok=True)
            raise
        workspace_identity['state'] = 'created' if created or prior_state == 'creating' else 'present'
        save(journal, transaction)
    operations = list(reversed(transaction['operations'])) if rollback else transaction['operations']
    for index, op in enumerate(operations):
        source, destination = root / op['source'], root / op['destination']
        if source == destination:
            if snapshot(source) not in {op['before'], op['after']}:
                raise ValueError(f'Intervening edit before write: {source}')
        elif snapshot(source) not in {None, op['before']} or snapshot(destination) not in {None, op['after']}:
            raise ValueError(f'Intervening edit before write: {source} / {destination}')
        output = source if rollback else destination
        encoded = op['before'] if rollback else op['after']
        if encoded is None:
            output.unlink(missing_ok=True)
        else:
            output.parent.mkdir(parents=True, exist_ok=True)
            data = base64.b64decode(encoded)
            temporary = output.with_name('.' + output.name + '.governance-write')
            op['temporary'] = temporary.relative_to(root).as_posix()
            save(journal, transaction)
            if temporary.exists():
                if temporary.is_symlink() or temporary.read_bytes() != data:
                    raise ValueError(f'Conflicting staged write at {temporary}; preserve it elsewhere before retrying')
            else:
                with temporary.open('xb') as stream:
                    stream.write(data)
                    stream.flush()
                    os.fsync(stream.fileno())
            if output.suffix == '.py':
                temporary.chmod(0o755)
            os.replace(temporary, output)
            fd = os.open(output.parent, os.O_RDONLY)
            try:
                os.fsync(fd)
            finally:
                os.close(fd)
        if source != destination and rollback:
            destination.unlink(missing_ok=True)
        transaction['done'].append(index)
        save(journal, transaction)
        if os.environ.get('GOVERNANCE_MIGRATION_INTERRUPT_AFTER') == str(index):
            raise RuntimeError(f'Injected interruption after operation {index}; use --resume or --rollback')
    if not rollback:
        for op in transaction['operations']:
            if op['source'] != op['destination']:
                source = root / op['source']
                if snapshot(source) not in {None, op['before']}:
                    raise ValueError(f'Intervening edit before source cleanup: {source}')
                source.unlink(missing_ok=True)
                parent = source.parent
                while parent != root:
                    try:
                        parent.rmdir()
                    except OSError:
                        break
                    parent = parent.parent
    transaction['state'] = 'rolled_back' if rollback else 'applied'
    if rollback and workspace_identity and workspace_identity.get('before') is None:
        current = get_workspace_id(root)
        if current not in {None, workspace_identity['value']}:
            raise ValueError(
                f"Workspace ID changed during rollback: expected {workspace_identity['value']}, found {current}"
            )
        if current == workspace_identity['value'] and workspace_identity.get('state') in {'created', 'creating'}:
            remove_workspace_id(root, workspace_identity['value'])
    save(journal, transaction)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--engine-dir')
    parser.add_argument('--project-docs-dir')
    parser.add_argument('--include', action='append', default=[])
    parser.add_argument('--exclude', action='append', default=[])
    parser.add_argument('--apply', action='store_true')
    recovery = parser.add_mutually_exclusive_group()
    recovery.add_argument('--resume', action='store_true')
    recovery.add_argument('--rollback', action='store_true')
    args = parser.parse_args()
    root = repository_root(Path(__file__))
    try:
        if args.resume or args.rollback:
            if not args.apply:
                raise ValueError('Recovery requires --apply')
            transaction = json.loads((root / JOURNAL).read_text())
            execute(root, transaction, args.rollback)
        else:
            transaction = plan(root, args.project_docs_dir, args.engine_dir, args.include, args.exclude)
            print(json.dumps({**transaction, 'operations': [{k:v for k,v in op.items() if k not in {'before','after'}} for op in transaction['operations']]}, indent=2))
            if args.apply and transaction['operations']:
                if transaction['ambiguous']:
                    paths = '\n'.join(f'  {path} — choose --include "{path}" or --exclude "{path}"' for path in transaction['ambiguous'])
                    raise ValueError('Resolve ambiguous ownership before apply; make one ownership decision for each file:\n' + paths)
                journal = root / JOURNAL
                if journal.exists():
                    raise ValueError(f'Existing transaction {root / JOURNAL}; recover or archive it before another migration')
                validate_staged(root, transaction)
                execute(root, transaction)
        return 0
    except (ValueError, OSError, RuntimeError) as error:
        print(f'Migration refused: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
