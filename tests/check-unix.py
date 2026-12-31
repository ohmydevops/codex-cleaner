"""Exercise only the read-only check command, using a synthetic SQLite database."""
import hashlib
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile

script = Path(__file__).resolve().parents[1] / 'codex-cleaner.sh'


def fingerprints(root):
    return {p.name: (p.stat().st_mtime_ns, hashlib.sha256(p.read_bytes()).digest())
            for p in root.iterdir()}


def check(message):
    before = fingerprints(base)
    result = subprocess.run(['bash', str(script), 'check'],
                            env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    assert result.returncode != 0 and message in result.stdout, result.stdout
    assert fingerprints(base) == before


with tempfile.TemporaryDirectory() as home:
    base = Path(home).resolve() / '.codex'
    base.mkdir()
    env = dict(PATH=os.environ['PATH'], HOME=str(base.parent), TMPDIR=str(base.parent))
    db = sqlite3.connect(base / 'logs_2.sqlite')
    db.execute('pragma journal_mode=wal')
    db.execute('create table sample(value text)')
    db.commit()
    check('SQLite WAL/SHM files present')
    check('Unsupported schema (SQLite quick_check passed)')
    db.close()
    check('Unsupported schema')
    (base / 'state_5.sqlite-wal').touch()
    check('Orphan SQLite sidecar')
    (base / 'goals_1.sqlite-shm').symlink_to(base / 'logs_2.sqlite')
    check('Unsafe database or sidecar')

# On Ctrl+C Bash may close the pipe before its scanner receives SIGINT.
# Exercise the actual embedded writer with a closed reader.
scanner = script.read_text().split('  python3 -I - "$root" "$kind" <<\'PY\'\n', 1)[1].split('\nPY\n', 1)[0]
with tempfile.TemporaryDirectory() as tree:
    for i in range(400):
        (Path(tree) / str(i)).touch()
    reader, writer = os.pipe()
    os.close(reader)
    try:
        proc = subprocess.run(['python3', '-I', '-c', scanner, tree, 'reset'],
                              stdout=writer, stderr=subprocess.PIPE, timeout=10)
    finally:
        os.close(writer)
    assert proc.returncode != 0 and not proc.stderr, proc.stderr
