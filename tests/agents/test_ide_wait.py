"""Tests for ide-wait, which blocks until a Claude Code IDE server serves a directory: some lock
under ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ide/ lists the directory (or its realpath) in
.workspaceFolders and names a live .pid. Exit 0 on a match, 1 on timeout, 2 on a usage error.
Every test points CLAUDE_CONFIG_DIR and HOME at its own temp dir, so the real ~/.claude/ide (and
the IDE servers running on this machine) are never read.

Run: python tests/agents/test_ide_wait.py
"""
import json
import os
import pathlib
import subprocess
import tempfile
import threading
import time
import unittest

REPO = pathlib.Path(__file__).resolve().parents[2]
SCRIPT = REPO / "localbin" / ".local" / "bin" / "ide-wait"
USAGE = "usage: ide-wait <dir> [timeout_seconds]"


class IdeWait(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        # Canonical from the start, so only the symlink test leans on the realpath fallback.
        root = pathlib.Path(os.path.realpath(self.tmp.name))
        self.config = root / "claude"
        self.config.mkdir()
        self.ide = self.config / "ide"
        self.project = root / "proj"
        self.project.mkdir()
        self.env = dict(os.environ, CLAUDE_CONFIG_DIR=str(self.config), HOME=str(root))

    def write_lock(self, name, pid, folders):
        # Renamed into place, so a poll never reads half a lock.
        self.ide.mkdir(exist_ok=True)
        part = self.ide / (name + ".part")
        part.write_text(json.dumps({"pid": pid, "workspaceFolders": folders}))
        os.replace(part, self.ide / name)

    def ide_wait(self, *args):
        """((returncode, stdout, stderr), elapsed seconds), run the way a caller on PATH runs it:
        through its shebang, not `bash <script>`."""
        self.assertTrue(os.access(SCRIPT, os.X_OK), f"{SCRIPT} is missing or not executable")
        start = time.monotonic()
        # 15 s is the default 10 s timeout plus slack: a script that never gives up fails here
        # instead of hanging the suite.
        r = subprocess.run([str(SCRIPT), *args], env=self.env, capture_output=True, text=True, timeout=15)
        return (r.returncode, r.stdout, r.stderr), time.monotonic() - start

    def test_match_exits_zero(self):
        self.write_lock("12345.lock", os.getpid(), [str(self.project)])
        result, elapsed = self.ide_wait(str(self.project))
        self.assertEqual(result, (0, "", ""))
        self.assertLess(elapsed, 1.0)

    def test_symlinked_dir_matches_realpath(self):
        link = self.project.parent / "link"
        link.symlink_to(self.project)
        self.write_lock("12345.lock", os.getpid(), [str(self.project)])
        result, _ = self.ide_wait(str(link))
        self.assertEqual(result, (0, "", ""))

    def test_dead_pid_ignored(self):
        child = subprocess.Popen(["true"])
        child.wait()  # reaped: nothing holds the pid any more, so `kill -0` on it fails
        self.write_lock("12345.lock", child.pid, [str(self.project)])
        result, elapsed = self.ide_wait(str(self.project), "0.5")
        self.assertEqual(result, (1, "", ""))
        self.assertLess(elapsed, 3.0, "the 0.5 s timeout argument was not honoured")

    def test_other_dir_ignored(self):
        # A sibling that starts with the waited-for path, so a substring match fails too.
        other = self.project.parent / "proj-other"
        other.mkdir()
        self.write_lock("12345.lock", os.getpid(), [str(other)])
        result, elapsed = self.ide_wait(str(self.project), "0.5")
        self.assertEqual(result, (1, "", ""))
        self.assertLess(elapsed, 3.0, "the 0.5 s timeout argument was not honoured")

    def test_malformed_lock_skipped(self):
        self.ide.mkdir()
        # Sorts before the valid lock, so the script meets the garbage first.
        (self.ide / "11111.lock").write_text("{not json")
        self.write_lock("22222.lock", os.getpid(), [str(self.project)])
        result, _ = self.ide_wait(str(self.project))
        self.assertEqual(result, (0, "", ""))

    def test_lock_appearing_later(self):
        self.ide.mkdir()
        timer = threading.Timer(0.4, self.write_lock, args=("12345.lock", os.getpid(), [str(self.project)]))
        timer.start()
        self.addCleanup(timer.join)  # runs before the temp dir is removed (cleanups are LIFO)
        result, _ = self.ide_wait(str(self.project), "3")
        self.assertEqual(result, (0, "", ""))

    def test_missing_ide_dir(self):
        result, elapsed = self.ide_wait(str(self.project), "0.5")
        self.assertEqual(result, (1, "", ""))
        self.assertLess(elapsed, 3.0, "the 0.5 s timeout argument was not honoured")

    def test_usage(self):
        (rc, _, stderr), _ = self.ide_wait()
        self.assertEqual(rc, 2)
        self.assertIn(USAGE, stderr)


if __name__ == "__main__":
    unittest.main()
