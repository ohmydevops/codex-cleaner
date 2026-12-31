"""No user databases or credentials. Exercise the CLI against a temporary profile."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile
from contextlib import closing

source = Path(__file__).resolve().parents[1] / 'codex-cleaner.sh'
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp).resolve()
    base = root / '.codex'
    base.mkdir()
    env = dict(PATH=os.environ['PATH'], HOME=str(root), TMPDIR=str(root))
    script = root / 'test.sh'
    path = base / 'logs_2.sqlite'
    wal = Path(str(path)+'-wal')
    shm = Path(str(path)+'-shm')

    def run(mode, answers='', success=True):
        result = subprocess.run(['bash', str(script), mode, '--plain'], cwd=root, env=env,
                                text=True, input=answers, capture_output=True, timeout=30)
        assert (result.returncode == 0) == success, (mode, result.stdout, result.stderr)
        return result.stdout + result.stderr

    def contents():
        return {f.name: f.read_bytes() for f in base.iterdir()}

    # The table and its only row are both in the WAL. Trust this one test
    # schema in a disposable script, without changing the shipping allowlist.
    with closing(sqlite3.connect(root / 'source.db')) as db:
        db.execute('PRAGMA journal_mode=WAL')
        db.execute('CREATE TABLE sample(value TEXT)')
        db.execute("INSERT INTO sample VALUES ('committed')")
        db.commit()
        db.row_factory = sqlite3.Row
        rows = [dict(row) for row in db.execute('SELECT type,name,tbl_name,sql FROM sqlite_schema')]
        digest = hashlib.sha256(json.dumps(rows, separators=(',', ':')).encode()).hexdigest()
        script.write_text(source.read_text().replace("'logs_2.sqlite':[0,", "'logs_2.sqlite':[0,'%s'," % digest))
        for suffix in ('','-wal','-shm'):
            shutil.copyfile(root / ('source.db'+suffix), base / (path.name+suffix))

    original = contents()
    assert 'Storage verified' in run('check')
    assert 'Cancelled' in run('reset', 'y\nQ\n')
    assert contents() == original
    # Changing a reviewed sidecar before confirmation invalidates the plan.
    with subprocess.Popen(['bash', str(script), 'reset', '--plain'], cwd=root, env=env,
                          text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as review:
        for line in review.stdout:
            if 'Nothing changes until' in line:
                break
        else:
            raise AssertionError('Missing reset review')
        os.utime(wal, (1000000000, 1000000000))
        output, _ = review.communicate('y\nRESET\n', timeout=15)
        assert review.returncode != 0 and 'changed since review' in output, output
        assert contents() == original
    wal.write_bytes(original[wal.name][:-1])
    assert 'truncated WAL' in run('reset', 'y\nRESET\n', False)
    wal.write_bytes(original[wal.name])
    with closing(sqlite3.connect(path)) as busy:
        busy.execute('BEGIN IMMEDIATE')
        # Opening and closing the database in the lock owner can release POSIX locks.
        before = {p.name: p.stat().st_mtime_ns for p in base.iterdir()}
        assert 'Database busy' in run('reset', 'y\nRESET\n', False)
        assert {p.name: p.stat().st_mtime_ns for p in base.iterdir()} == before
        busy.rollback()
    # Closing a writer can itself checkpoint. Recreate the original layout.
    for name, data in original.items():
        (base / name).write_bytes(data)
    run('reset', 'y\nRESET\n')
    assert not contents()
    for name, data in original.items():
        (base / name).write_bytes(data)
    run('restore', '1\nQ\n')
    assert contents() == original
    run('restore', '1\nRESTORE\n')
    assert set(contents()) == {path.name}
    # A leftover index with no WAL must also be handled by SQLite.
    shm.write_bytes(original[shm.name])
    run('restore', '1\nRESTORE\n')
    assert set(contents()) == {path.name}
    with closing(sqlite3.connect(path.as_uri()+'?immutable=1', uri=True)) as restored:
        assert restored.execute('SELECT * FROM sample').fetchall() == [('committed',)]
        assert restored.execute('PRAGMA integrity_check').fetchone() == ('ok',)
