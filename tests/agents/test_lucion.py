import json
import os
import pathlib
import subprocess
import tempfile
import threading
import time
import unittest

REPO = pathlib.Path(__file__).resolve().parents[2]
SCRIPT = REPO / "localbin" / ".local" / "bin" / "lucion"
OK, USAGE, NO_LEASE, BUSY = 0, 2, 3, 4
NO_PID = object()


class Lucion(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = pathlib.Path(tmp.name)
        self.state = self.root / "state"
        self.lease = self.state / "lucion-lease.json"
        self.processes = {}

    def pid_of(self, session):
        if session not in self.processes:
            process = subprocess.Popen(["sleep", "300"])
            self.addCleanup(process.wait)
            self.addCleanup(process.kill)
            self.processes[session] = process
        return self.processes[session].pid

    def env(self, session, pid=None):
        env = {k: v for k, v in os.environ.items() if not k.startswith("CLAUDE")}
        env["LUCION_STATE_DIR"] = str(self.state)
        if session:
            env["CLAUDE_CODE_SESSION_ID"] = session
            if pid is not NO_PID:
                env["CLAUDE_PID"] = str(pid or self.pid_of(session))
        return env

    def lucion(self, session, *args, pid=None):
        self.assertTrue(os.access(SCRIPT, os.X_OK), f"{SCRIPT} is missing or not executable")
        run = subprocess.run(
            [str(SCRIPT), *args], env=self.env(session, pid), capture_output=True, text=True, timeout=30
        )
        return run.returncode, run.stdout + run.stderr

    def code(self, session, *args, **kwargs):
        return self.lucion(session, *args, **kwargs)[0]

    def edit_lease(self, **changes):
        self.lease.write_text(json.dumps({**json.loads(self.lease.read_text()), **changes}))

    def dead_pid(self):
        process = subprocess.Popen(["true"])
        process.wait()
        return process.pid

    def test_session_without_a_lease_is_refused_and_told_what_to_run(self):
        code, text = self.lucion("one", "permit")
        self.assertEqual(code, NO_LEASE)
        self.assertIn("lucion acquire", text)

    def test_owner_is_permitted_and_another_session_is_not(self):
        self.assertEqual(self.code("one", "acquire", "--for", "iOS simulator run"), OK)
        self.assertEqual(self.code("one", "permit"), OK)
        code, text = self.lucion("two", "permit")
        self.assertEqual(code, BUSY)
        self.assertIn("iOS simulator run", text)

    def test_second_session_cannot_acquire_or_release(self):
        self.lucion("one", "acquire")
        self.assertEqual(self.code("two", "acquire"), BUSY)
        self.assertEqual(self.code("two", "release"), BUSY)
        self.assertEqual(self.code("one", "permit"), OK)

    def test_release_hands_it_over(self):
        self.lucion("one", "acquire")
        self.assertEqual(self.code("one", "release"), OK)
        self.assertEqual(self.code("one", "permit"), NO_LEASE)
        self.assertEqual(self.code("two", "acquire"), OK)

    def test_expired_lease_is_free(self):
        self.lucion("one", "acquire")
        self.edit_lease(expires_at=time.time() - 1)
        self.assertEqual(self.code("one", "permit"), NO_LEASE)
        self.assertEqual(self.code("two", "acquire"), OK)

    def test_lease_of_an_ended_session_is_free(self):
        self.lucion("one", "acquire", pid=self.dead_pid())
        self.assertEqual(self.code("two", "acquire"), OK)

    def test_unreadable_lease_is_free(self):
        self.state.mkdir()
        self.lease.write_text("{")
        self.assertEqual(self.code("one", "permit"), NO_LEASE)
        self.assertEqual(self.code("one", "acquire"), OK)

    def test_use_renews_the_lease(self):
        self.lucion("one", "acquire", "--ttl", "600")
        self.edit_lease(expires_at=time.time() + 5)
        self.assertEqual(self.code("one", "permit"), OK)
        self.assertGreater(json.loads(self.lease.read_text())["expires_at"], time.time() + 590)

    def test_use_does_not_renew_a_persons_lease(self):
        self.lucion(None, "acquire")
        before = self.lease.read_text()
        self.assertEqual(self.code(None, "permit"), OK)
        self.assertEqual(self.code("one", "permit"), BUSY)
        self.assertEqual(self.lease.read_text(), before)

    def test_help_says_whose_lease_use_renews(self):
        text = " ".join(self.lucion(None, "--help")[1].split())
        self.assertIn("a session's lease is renewed by each ssh use; a person's lasts for its --ttl", text)

    def test_help_gives_an_example_purpose(self):
        self.assertIn('--for "iOS simulator run"', self.lucion(None, "--help")[1])

    def test_runs_under_the_system_python(self):
        self.assertEqual(SCRIPT.read_text().splitlines()[0], "#!/usr/bin/python")

    def test_a_session_keeps_its_lease_when_its_id_changes(self):
        for command in ("permit", "acquire"):
            with self.subTest(command=command):
                self.lucion("before", "acquire", pid=os.getpid())
                self.assertEqual(self.code("after", command, pid=os.getpid()), OK)
                self.assertEqual(json.loads(self.lease.read_text())["owner"], "after")
                self.assertEqual(self.code("after", "release", pid=os.getpid()), OK)
        self.lucion("before", "acquire", pid=os.getpid())
        self.assertEqual(self.code("after", "release", pid=os.getpid()), OK)
        self.assertFalse(self.lease.exists())

    def test_a_session_without_a_pid_never_takes_a_persons_lease(self):
        self.lucion(None, "acquire")
        for command in ("permit", "acquire", "release"):
            with self.subTest(command=command):
                self.assertEqual(self.code("one", command, pid=NO_PID), BUSY)

    def test_lease_of_the_wrong_shape_is_free(self):
        self.lucion("one", "acquire")
        good = json.loads(self.lease.read_text())
        shapes = [{}, [], None, "lease", 7]
        shapes += [{k: v for k, v in good.items() if k != key} for key in good]
        shapes += [{**good, key: []} for key in good]
        for shape in shapes:
            with self.subTest(shape=shape):
                self.lease.write_text(json.dumps(shape))
                self.assertEqual(self.lucion("two", "status"), (OK, "lucion is free\n"))
                self.assertEqual(self.code("two", "permit"), NO_LEASE)
                self.assertEqual(self.code("two", "release"), OK)
                self.lease.write_text(json.dumps(shape))
                self.assertEqual(self.code("two", "acquire"), OK)
                self.assertEqual(self.code("two", "release"), OK)

    def test_acquire_again_keeps_what_was_not_passed(self):
        def kept(*args):
            self.assertEqual(self.code("one", "acquire", *args), OK)
            lease = json.loads(self.lease.read_text())
            return lease["purpose"], lease["ttl"]

        self.assertEqual(kept(), ("", 1800))
        self.assertEqual(kept("--for", "signing test", "--ttl", "600"), ("signing test", 600))
        self.assertEqual(kept(), ("signing test", 600))
        self.assertEqual(kept("--ttl", "900"), ("signing test", 900))
        self.assertEqual(kept("--for", "other"), ("other", 900))
        self.assertEqual(kept("--for", ""), ("", 900))

    def test_refused_use_does_not_renew_the_lease(self):
        self.lucion("one", "acquire")
        before = self.lease.read_text()
        self.lucion("two", "permit")
        self.assertEqual(self.lease.read_text(), before)

    def test_wait_takes_the_lease_when_it_is_released(self):
        self.lucion("one", "acquire")
        release = threading.Timer(1.5, self.lucion, ("one", "release"))
        release.start()
        self.addCleanup(release.join)
        started = time.monotonic()
        self.assertEqual(self.code("two", "acquire", "--wait", "20"), OK)
        self.assertGreater(time.monotonic() - started, 1)
        self.assertEqual(self.code("two", "permit"), OK)

    def test_wait_gives_up(self):
        self.lucion("one", "acquire")
        started = time.monotonic()
        self.assertEqual(self.code("two", "acquire", "--wait", "2"), BUSY)
        self.assertLess(time.monotonic() - started, 10)

    def test_only_one_of_many_sessions_gets_it(self):
        sessions = [f"s{n}" for n in range(12)]
        runs = [
            subprocess.Popen(
                [str(SCRIPT), "acquire"], env=self.env(s), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )
            for s in sessions
        ]
        self.assertEqual(sorted(run.wait(30) for run in runs), [OK] + [BUSY] * 11)

    def test_a_person_in_a_terminal_is_always_permitted_and_can_free_it(self):
        self.lucion("one", "acquire")
        self.assertEqual(self.code(None, "permit"), OK)
        self.assertEqual(self.code(None, "release"), OK)
        self.assertEqual(self.code("one", "permit"), NO_LEASE)

    def test_a_person_can_reserve_it_against_every_session(self):
        self.assertEqual(self.code(None, "acquire", "--for", "using it myself"), OK)
        code, text = self.lucion("one", "acquire")
        self.assertEqual(code, BUSY)
        self.assertIn("using it myself", text)

    def test_status_names_the_holder_and_never_takes_or_renews(self):
        self.assertEqual(self.lucion("two", "status"), (OK, "lucion is free\n"))
        self.lucion("one", "acquire", "--for", "signing test")
        before = self.lease.read_text()
        self.assertIn("signing test", self.lucion("two", "status")[1])
        self.assertEqual(self.lease.read_text(), before)

    def test_bad_arguments(self):
        for args in ([], ["acquire", "--ttl", "59"], ["acquire", "--ttl", "7201"], ["acquire", "--wait", "3601"]):
            with self.subTest(args=args):
                self.assertEqual(self.code("one", *args), USAGE)

    def ssh(self, session, command=SCRIPT):
        config = self.root / "ssh_config"
        reached = self.root / "reached"
        reached.unlink(missing_ok=True)
        config.write_text(
            f'Match originalhost lucion exec "[ $CLAUDE_CODE_SESSION_ID ] && ! {command} permit"\n'
            "    ProxyCommand false\n    ControlPath none\n\n"
            f"Host lucion\n    HostName 127.0.0.1\n    ProxyCommand touch {reached}\n"
        )
        run = subprocess.run(
            ["ssh", "-F", str(config), "-o", "BatchMode=yes", "lucion", "true"],
            env=self.env(session),
            capture_output=True,
            text=True,
            timeout=30,
        )
        return reached.exists(), run.stderr

    def test_ssh_refuses_before_it_connects(self):
        self.lucion("one", "acquire")
        self.assertTrue(self.ssh("one")[0])
        reached, errors = self.ssh("two")
        self.assertFalse(reached)
        self.assertIn("reserved", errors)

    def test_ssh_without_the_command_lets_only_a_person_through(self):
        missing = self.root / "lucion"
        self.assertTrue(self.ssh(None, missing)[0])
        self.assertFalse(self.ssh("one", missing)[0])


if __name__ == "__main__":
    unittest.main()
