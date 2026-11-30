"""Self-test for `.sm-write.lock` cleanup in tools/sm_transaction.py.

Bug under test: commit_files() left `.sm-write.lock` behind after a successful
commit, so SuperMemo 19 read the collection as "in use" and reported errors.

Cases:
  * successful commit       -> no lock file, no transaction dir, bytes correct
  * exception mid-commit     -> rollback, no lock file
  * process interruption     -> no lock file, pending journal still recoverable
  * rollback failure         -> no lock file, journal retained
  * recover()/check command  -> no lock file left behind
  * crashed-writer leftover  -> reused, then removed
  * live writer              -> still blocks, its lock file is not stolen
  * cross-process contention -> still blocks (real OS lock, not just in-process)
  * real collection copy     -> copy of EXTEST_base is left byte-identical with
                                no lock and no transaction dir; source untouched

Run:
  python tests/test_lock_cleanup.py -v
"""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

REPO = Path(__file__).resolve().parents[1]
TOOLS = REPO / 'tools'
sys.path.insert(0, str(TOOLS))
import sm_transaction as T  # noqa: E402

SAMPLE = Path(r'C:\supermemo\systems\EXTEST_base')
LOCK = T.LOCK
TRANSACTION = T.TRANSACTION


def tree_digest(root):
    """sha256 of every file under root, as {relative posix path: hex}."""
    out = {}
    for path in sorted(Path(root).rglob('*')):
        if path.is_file():
            out[path.relative_to(root).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    return out


class LockCleanupTests(unittest.TestCase):
    def setUp(self):
        tmp_root = REPO / '_tmp'
        tmp_root.mkdir(exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(prefix='lockfix-', dir=str(tmp_root))
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.a, self.b = self.root / 'a', self.root / 'b'
        self.a.write_bytes(b'old-a')

    def assertClean(self, root=None):
        root = root or self.root
        self.assertFalse((root / LOCK).exists(), 'leftover .sm-write.lock')
        self.assertFalse((root / TRANSACTION).exists(), 'leftover .sm-transaction')

    # ---------------------------------------------------------------- success
    def test_success_commit_removes_lock(self):
        T.commit_files(self.root, {self.a: b'new-a', self.b: b'new-b'})
        self.assertEqual(self.a.read_bytes(), b'new-a')
        self.assertEqual(self.b.read_bytes(), b'new-b')
        self.assertClean()
        self.assertEqual(T.recover(self.root), 'none')
        self.assertClean()

    def test_repeated_commits_leave_no_lock(self):
        for i in range(3):
            T.commit_files(self.root, {self.a: ('v%d' % i).encode()})
            self.assertClean()
        self.assertEqual(self.a.read_bytes(), b'v2')

    def test_empty_mapping_still_removes_lock(self):
        T.commit_files(self.root, {})
        self.assertClean()

    # -------------------------------------------------------------- exception
    def test_exception_mid_commit_leaves_no_lock(self):
        original = T._replace_bytes

        def fail(path, data):
            if path == self.b and data == b'new-b':
                raise OSError('injected failure')
            return original(path, data)

        with patch.object(T, '_replace_bytes', side_effect=fail):
            with self.assertRaises(OSError):
                T.commit_files(self.root, {self.a: b'new-a', self.b: b'new-b'})
        self.assertEqual(self.a.read_bytes(), b'old-a')   # rolled back
        self.assertFalse(self.b.exists())
        self.assertClean()

    def test_interruption_leaves_no_lock_but_keeps_journal(self):
        original = T._replace_bytes

        def crash(path, data):
            if path == self.b:
                raise SystemExit('simulated process interruption')
            return original(path, data)

        with patch.object(T, '_replace_bytes', side_effect=crash):
            with self.assertRaises(SystemExit):
                T.commit_files(self.root, {self.a: b'new-a', self.b: b'new-b'})
        # Interruption is not an ordinary exception: the journal must survive,
        # but the lock must not (that is what breaks SuperMemo).
        self.assertFalse((self.root / LOCK).exists(), 'lock survived a crash')
        self.assertTrue((self.root / TRANSACTION / 'journal.json').exists())
        with self.assertRaises(T.RecoveryRequired):
            T.commit_files(self.root, {self.a: b'other'})
        self.assertEqual(T.recover(self.root), 'rolled-back')
        self.assertEqual(self.a.read_bytes(), b'old-a')
        self.assertClean()

    def test_rollback_failure_leaves_no_lock(self):
        original = T._replace_bytes

        def fail(path, data):
            if path == self.b or (path == self.a and data == b'old-a'):
                raise OSError('failure')
            return original(path, data)

        with patch.object(T, '_replace_bytes', side_effect=fail):
            with self.assertRaises(T.RecoveryRequired):
                T.commit_files(self.root, {self.a: b'new-a', self.b: b'new-b'})
        self.assertFalse((self.root / LOCK).exists(), 'lock survived rollback failure')
        self.assertTrue((self.root / TRANSACTION / 'journal.json').exists())
        self.assertEqual(T.recover(self.root), 'rolled-back')
        self.assertEqual(self.a.read_bytes(), b'old-a')
        self.assertClean()

    def test_cleanup_interruption_leaves_no_lock(self):
        with patch.object(T, '_cleanup', side_effect=SystemExit):
            with self.assertRaises(SystemExit):
                T.commit_files(self.root, {self.a: b'new-a'})
        self.assertFalse((self.root / LOCK).exists())
        self.assertEqual(T.recover(self.root), 'committed')
        self.assertEqual(self.a.read_bytes(), b'new-a')

    def test_recover_on_clean_collection_leaves_no_lock(self):
        self.assertEqual(T.recover(self.root), 'none')
        self.assertClean()

    # ------------------------------------------------------ stale / contention
    def test_stale_lock_from_killed_process_is_reused_and_removed(self):
        (self.root / LOCK).write_bytes(b'\0')
        self.assertTrue((self.root / LOCK).exists())
        T.commit_files(self.root, {self.a: b'new-a'})
        self.assertEqual(self.a.read_bytes(), b'new-a')
        self.assertClean()

    def test_live_writer_still_blocks_and_keeps_its_own_lock(self):
        with T._locked(self.root):
            self.assertTrue((self.root / LOCK).exists(), 'holder lost its lock file')
            with self.assertRaises(OSError):
                T.commit_files(self.root, {self.a: b'bad'})
            with self.assertRaises(OSError):
                T.recover(self.root)
            # The losing writer must not delete the winner's lock file.
            self.assertTrue((self.root / LOCK).exists(), 'loser deleted the holder lock')
        self.assertEqual(self.a.read_bytes(), b'old-a')
        self.assertClean()

    def test_cross_process_contention(self):
        code = (
            'import sys, time\n'
            'sys.path.insert(0, sys.argv[2])\n'
            'from pathlib import Path\n'
            'import sm_transaction as T\n'
            'with T._locked(Path(sys.argv[1])):\n'
            '    sys.stdout.write("locked\\n")\n'
            '    sys.stdout.flush()\n'
            '    time.sleep(float(sys.argv[3]))\n'
        )
        child = subprocess.Popen(
            [sys.executable, '-c', code, str(self.root), str(TOOLS), '1.2'],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            line = child.stdout.readline().strip()
            if line != 'locked':
                self.fail('helper process did not take the lock: %r / %r'
                          % (line, child.stderr.read()))
            self.assertTrue((self.root / LOCK).exists())
            with self.assertRaises(OSError):
                T.commit_files(self.root, {self.a: b'bad'})
            self.assertEqual(self.a.read_bytes(), b'old-a')
        finally:
            child.wait(timeout=30)
            child.stdout.close()
            child.stderr.close()
        self.assertClean()                      # the child removed its own lock
        T.commit_files(self.root, {self.a: b'new-a'})
        self.assertEqual(self.a.read_bytes(), b'new-a')
        self.assertClean()

    # ------------------------------------------------------------------- CLI
    def test_cli_check_reports_and_clears_stale_lock(self):
        script = str(TOOLS / 'sm_transaction.py')
        clean = subprocess.run([sys.executable, script, 'check', str(self.root)],
                               capture_output=True, text=True)
        self.assertEqual(clean.stdout.strip(), 'ready', clean.stderr)
        self.assertClean()

        (self.root / LOCK).write_bytes(b'\0')
        stale = subprocess.run([sys.executable, script, 'check', str(self.root)],
                               capture_output=True, text=True)
        self.assertEqual(stale.stdout.strip(), 'ready (stale lock removed)', stale.stderr)
        self.assertClean()

        with T._locked(self.root):
            busy = subprocess.run([sys.executable, script, 'check', str(self.root)],
                                  capture_output=True, text=True)
        self.assertNotEqual(busy.returncode, 0)
        self.assertEqual(busy.stdout.strip(), '')
        self.assertIn('busy', busy.stderr.lower())
        self.assertClean()

    # ------------------------------------------------- real collection on copy
    @unittest.skipUnless(SAMPLE.is_dir(), 'sample collection %s not present' % SAMPLE)
    def test_real_collection_copy_keeps_no_lock(self):
        source_before = tree_digest(SAMPLE)
        copy = self.root / 'EXTEST_base'
        shutil.copytree(SAMPLE, copy)
        before = tree_digest(copy)

        info = copy / 'info' / 'ElementInfo.dat'
        cont = copy / 'info' / 'contents.dat'
        rtx = copy / 'registry' / 'Text.rtx'
        mapping = {p: p.read_bytes() for p in (info, cont, rtx) if p.is_file()}
        self.assertTrue(mapping, 'no collection files to rewrite')

        T.commit_files(copy, mapping)

        self.assertClean(copy)
        self.assertEqual(tree_digest(copy), before, 'rewriting identical bytes changed files')
        self.assertEqual(tree_digest(SAMPLE), source_before, 'source collection was modified')

        # And a genuinely modified write on the copy also cleans up.
        if info in mapping:
            bigger = info.read_bytes() + bytes(118)   # DIM=118, content irrelevant here
            T.commit_files(copy, {info: bigger})
            self.assertClean(copy)
            self.assertEqual(len(info.read_bytes()), len(bigger))
            self.assertEqual(tree_digest(SAMPLE), source_before, 'source collection was modified')


if __name__ == '__main__':
    unittest.main(verbosity=2)
