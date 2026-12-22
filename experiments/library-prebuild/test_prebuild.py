import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import prebuild  # noqa: E402
import sample  # noqa: E402

FILES = {
    "InitECandidate/Bytes0.lean": "def bytes := 1\n",
    "InitECandidate/Proofs/A.lean": "import InitE\nimport InitECandidate.Bytes0\ntheorem a : base = 1 := rfl\n",
    "InitECandidate/Proofs/B.lean": "import InitECandidate.Proofs.A\ntheorem b : base = 1 := a\n",
    "InitECandidate/Proofs/Unused.lean": "import InitECandidate.Proofs.A\n",
    "InitECandidate/Solver/S.lean": "/- import InitECandidate.Proofs.Unused -/\nimport InitECandidate.Proofs.B\ntheorem s : base = 1 := b\n",
    "Solution.lean": "import InitECandidate.Solver.S\ntheorem z : base = 1 := s\n",
}
LAKEFILE = """name = "Toy"
[[lean_lib]]
name = "InitE"
[[lean_lib]]
name = "InitECandidate"
srcDir = "submission"
[[lean_lib]]
name = "Submission"
srcDir = "submission"
roots = ["Solution"]
"""


class Case(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def project(self, name):
        project = self.root / name
        for path, text in FILES.items():
            target = project / "submission" / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(text)
        (project / "InitE.lean").write_text("def base := 1\n")
        (project / "lakefile.toml").write_text(LAKEFILE)
        shutil.copy(prebuild.ROOT / "lean-toolchain", project / "lean-toolchain")
        return project

    def store(self):
        store = self.root / "store"
        for kind in prebuild.ARTIFACTS:
            prebuild.library_dir(store, kind).mkdir(parents=True)
            (prebuild.library_dir(store, kind) / "A.bin").write_bytes(b"one")
        self.save(store)
        return store

    def save(self, store):
        (store / "manifest.json").write_text(json.dumps({
            "key": prebuild.library_key(prebuild.ROOT), "modules": ["InitECandidate.Proofs.A"],
            "fingerprint": prebuild.fingerprint(store)}))


class Graph(Case):
    def test_targets_are_the_library_modules_used_by_submission_code(self):
        graph = prebuild.reachable(self.project("p") / "submission", "Solution")
        self.assertEqual(prebuild.library_modules(graph), {"InitECandidate.Proofs.A", "InitECandidate.Proofs.B"})
        self.assertEqual(prebuild.library_targets(graph), ["InitECandidate.Proofs.B"])

    def test_unknown_root_is_an_error(self):
        with self.assertRaises(prebuild.ExperimentError):
            prebuild.reachable(self.root, "Solution")

    def test_submission_code_is_removed_before_the_library_build(self):
        source = self.project("p") / "submission"
        prebuild.remove_submission_code(source)
        self.assertFalse((source / "InitECandidate/Solver").exists())
        self.assertEqual((source / "Solution.lean").read_text(), "")
        self.assertTrue((source / "InitECandidate/Proofs/B.lean").is_file())


class Store(Case):
    def test_intact_store_is_accepted(self):
        prebuild.load_store(self.store(), {"InitECandidate.Proofs.A"})

    def test_rewritten_file_is_refused_even_with_size_and_mtime_restored(self):
        store = self.store()
        path = prebuild.library_dir(store, "ir") / "A.bin"
        before = path.stat()
        path.write_bytes(b"two")
        os.utime(path, ns=(before.st_atime_ns, before.st_mtime_ns))
        with self.assertRaisesRegex(prebuild.ExperimentError, "changed"):
            prebuild.load_store(store, set())

    def test_added_file_is_refused(self):
        store = self.store()
        (prebuild.library_dir(store, "ir") / "extra").write_text("x")
        with self.assertRaisesRegex(prebuild.ExperimentError, "changed"):
            prebuild.load_store(store, set())

    def test_missing_module_is_refused(self):
        with self.assertRaisesRegex(prebuild.ExperimentError, "lacks 1"):
            prebuild.load_store(self.store(), {"InitECandidate.Proofs.B"})

    def test_different_inputs_are_refused(self):
        store = self.store()
        with mock.patch.object(prebuild, "library_key", return_value="other"):
            with self.assertRaisesRegex(prebuild.ExperimentError, "different inputs"):
                prebuild.load_store(store, set())

    def test_key_changes_with_the_challenge(self):
        project = self.project("p")
        before = prebuild.library_key(project)
        (project / "InitE.lean").write_text("def base := 2\n")
        self.assertNotEqual(before, prebuild.library_key(project))


class Instrumented(Case):
    def run_stage(self, store):
        """Drive the wrapped verifier functions with a stand-in sandbox."""
        project, seen = self.root / "project", {}

        def prepare(trusted, source, target, values, **kwargs):
            target.mkdir()
            return "digest"

        def command(cmd, target, *args, **kwargs):
            return ["systemd-run", "-p", "ReadWritePaths=x", "--", *cmd], {}

        with mock.patch.object(prebuild.verify, "prepare_project", prepare), \
                mock.patch.object(prebuild.verify, "linux_command", command):
            with prebuild.instrumented(self.root / "out", store) as stages:
                seen["probe"] = prebuild.verify.linux_command(["true"], self.root / "elsewhere")[0]
                prebuild.verify.prepare_project(None, None, project, {})
                seen["build"] = prebuild.verify.linux_command(["lake"], project)[0]
                text = ("print('Built InitECandidate.Proofs.A (1s)\\nBuilt InitECandidate.Proofs.A:c (1s)\\n"
                        "Built Solution (1s)\\nReplayed InitECandidate.Proofs.B\\nBuilt InitE (1s)')")
                prebuild.verify.run_checked([sys.executable, "-c", text], self.root, dict(os.environ),
                                            self.root / "candidate-build.log")
            self.assertIs(prebuild.verify.linux_command, command)
        return project, seen, stages

    def test_reuse_mounts_the_store_read_only_for_builds_only(self):
        store = self.store()
        project, seen, _ = self.run_stage(store)
        mounts = [arg for arg in seen["build"] if arg.startswith("BindReadOnlyPaths=")]
        self.assertEqual(mounts, [f"BindReadOnlyPaths={store}/{kind}/InitECandidate/Proofs:"
                                  f"{project}/.lake/build/{kind}/InitECandidate/Proofs"
                                  for kind in prebuild.ARTIFACTS])
        self.assertLess(seen["build"].index(mounts[-1]), seen["build"].index("--"))
        self.assertTrue(all(Path(mount.split(":")[1]).is_dir() for mount in mounts))
        self.assertNotIn("BindReadOnlyPaths", " ".join(seen["probe"]))

    def test_clean_changes_no_command_and_counts_built_modules(self):
        project, seen, stages = self.run_stage(None)
        self.assertEqual(seen["build"], ["systemd-run", "-p", "ReadWritePaths=x", "--", "lake"])
        self.assertFalse((project / ".lake").exists())
        self.assertEqual(stages[-1]["built"], {"library": 1, "solver": 1, "other": 1})


class Arm(Case):
    def arm(self, library, built, status="build_checked"):
        project = self.project("p")

        def check(work):
            # Stand in for the build: report `built` library modules through the wrapped runner.
            lines = "".join(f"Built InitECandidate.Proofs.{name}\\n" for name in built)
            prebuild.verify.run_checked([sys.executable, "-c", f"print('{lines}')"], self.root,
                                        dict(os.environ), self.root / "candidate-build.log")
            return {"status": status, "claim": {"K": 1}, "reason": "why"}

        with mock.patch.object(prebuild, "ROOT", project), \
                mock.patch.dict(prebuild.CHECKS, {"build": (check, "build_checked")}), \
                mock.patch.object(prebuild, "load_store"), mock.patch.object(prebuild, "write_probe"), \
                mock.patch.object(prebuild.verify, "tools_env"):
            return prebuild.arm(library, "build", self.root / "store", self.root / "work", self.root / "out")

    def test_expected_module_counts_pass(self):
        self.assertEqual(self.arm("clean", ["A", "B"])["problems"], [])

    def test_reuse_that_rebuilds_the_library_is_a_problem(self):
        self.assertEqual(self.arm("reuse", ["A"])["problems"], ["built 1 library modules, expected 0"])

    def test_rejection_is_a_problem(self):
        self.assertEqual(self.arm("clean", ["A", "B"], "rejected")["problems"], ["why"])


class Compare(Case):
    def pair(self, name, clean, reuse, **changes):
        directory = self.root / name
        directory.mkdir()
        for side, seconds in (("clean", clean), ("reuse", reuse)):
            report = {"library": side, "check": "build", "seconds": seconds, "problems": [], "verdict": {"claim": 1}}
            (directory / f"{side}.json").write_text(json.dumps({**report, **(changes if side == "reuse" else {})}))
        return directory

    def test_every_pair_must_save_the_minimum(self):
        good, poor = self.pair("a", 16200, 10800), self.pair("b", 16200, 14400)
        self.assertTrue(prebuild.compare([good], 1)["passed"])
        both = prebuild.compare([good, poor], 1)
        self.assertFalse(both["passed"])
        self.assertEqual(both["median_saved_hours"], 1.0)

    def test_disagreement_or_failure_never_passes(self):
        self.assertFalse(prebuild.compare([self.pair("a", 9e4, 1, verdict={"claim": 2})], 1)["passed"])
        self.assertFalse(prebuild.compare([self.pair("b", 9e4, 1, problems=["x"])], 1)["passed"])

    def test_missing_report_never_passes(self):
        self.assertFalse(prebuild.compare([self.root / "none"], 1)["passed"])


class Sampler(unittest.TestCase):
    def test_stat_with_spaces_and_brackets_in_the_name(self):
        fields = ["S"] + ["0"] * 10 + ["7", "5"] + ["0"] * 8 + ["42"]
        self.assertEqual(sample.parse_stat(f"9 (a (b) c) {' '.join(fields)}"), ("a (b) c", 12, 42))

    def test_stages(self):
        def row(seconds, **groups):
            return {"seconds": seconds, "groups": {name: {"count": 1, "cpu": cpu, "rss": 1024**3}
                                                   for name, cpu in groups.items()}}
        rows = [row(1, lake=99), row(10, lake=0, comparator=0, lean=200), row(10, lake=0, comparator=1, lean4export=9),
                row(20, lake=0, comparator=19), row(60, lake=0, comparator=350)]
        summary = {item["stage"]: item for item in sample.summarize(rows)}
        self.assertEqual(list(summary), ["build", "export", "single-threaded comparator work", "check proofs"])
        self.assertEqual(summary["check proofs"]["percent"], 60.0)
        self.assertEqual(summary["build"]["average_cores"], 20.0)


class RealLake(Case):
    def test_lake_accepts_a_moved_read_only_library_and_rebuilds_a_changed_solver(self):
        toolchain = (prebuild.ROOT / "lean-toolchain").read_text().strip().replace("/", "--").replace(":", "---")
        lake = Path.home() / ".elan/toolchains" / toolchain / "bin/lake"
        if not lake.is_file():
            self.skipTest(f"{toolchain} is not installed")

        def build(project, *targets):
            log = self.root / "build.log"
            result = subprocess.run([lake, "build", *targets], cwd=project, text=True, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, env={**os.environ, "LAKE_ARTIFACT_CACHE": "false"})
            self.assertEqual(result.returncode, 0, result.stdout)
            log.write_text(result.stdout)
            return prebuild.count_built(log)

        first, second = self.project("first"), self.project("second")
        targets = prebuild.library_targets(prebuild.reachable(first / "submission", "Solution"))
        prebuild.remove_submission_code(first / "submission")
        self.assertEqual(build(first, *["+" + name for name in targets])["library"], 2)
        moved = []
        for kind in prebuild.ARTIFACTS:
            target = prebuild.library_dir(second / ".lake/build", kind)
            target.parent.mkdir(parents=True)
            prebuild.library_dir(first / ".lake/build", kind).rename(target)
            moved.append(target)
        try:
            for target in moved:
                subprocess.run(["chmod", "-R", "a-w", target], check=True)
            self.assertEqual(build(second, "Submission")["library"], 0)
            (second / "submission/InitECandidate/Solver/S.lean").write_text(
                "import InitECandidate.Proofs.B\ntheorem s : base = 1 := a\n")
            again = build(second, "Submission")
            self.assertEqual((again["library"], again["solver"]), (0, 2))
        finally:
            for target in moved:
                subprocess.run(["chmod", "-R", "u+w", target], check=True)


if __name__ == "__main__":
    unittest.main()
