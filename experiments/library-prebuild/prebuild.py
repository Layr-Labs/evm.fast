#!/usr/bin/env python3
"""Measure an EVM.fast verification with and without a prebuilt copy of the frozen proof library.

  prebuild  build the library once from the frozen sources, with no submission code present
  arm       time one verification: --library clean (today's behaviour) or reuse
  compare   summarise paired arm reports

The verifier is used unmodified. For a reuse arm this file wraps three of its functions in
memory: prepare_project adds two empty mount points, linux_command mounts the prebuilt files
over them read-only, and run_checked records stage times and the full build output.
This is an experiment. Its results are not scores.
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import statistics
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "verifier"), str(ROOT / "scripts")]
import run  # noqa: E402
import verify  # noqa: E402
from check_submission import FROZEN_MANIFEST_NAME, imports  # noqa: E402

LIBRARY = "InitECandidate.Proofs."
# Lake keeps .olean, .ilean, traces and hashes in lib/lean, and generated C in ir.
ARTIFACTS = ("lib/lean", "ir")
KEY_FILES = ("lean-toolchain", "lakefile.toml", "lake-manifest.json", "Guest.lean", "InitE.lean",
             f"verifier/{FROZEN_MANIFEST_NAME}")
KEY_TREES = ("Guest", "InitE")
# A solver module with a small import closure: 75 library and 10 solver modules at 4cd98a1.
# Not light: Solver.Gate makes every solver module need two library files of 31-38 GB each.
SMOKE_TARGET = "InitECandidate.Solver.LineBound.Basic"
BUILT = re.compile(r"\bBuilt ([A-Za-z_][\w'.]*)")


class ExperimentError(RuntimeError):
    pass


def library_dir(build: Path, kind: str) -> Path:
    return build / kind / "InitECandidate" / "Proofs"


def reachable(submission: Path, root: str) -> dict[str, list[str]]:
    """Map each submission module reachable from root to its imports, from source text alone."""
    graph: dict[str, list[str]] = {}
    pending = [root]
    while pending:
        module = pending.pop()
        path = submission / (module.replace(".", "/") + ".lean")
        if module in graph or not path.is_file():
            continue
        graph[module] = imports(path.read_text())
        pending.extend(graph[module])
    if root not in graph:
        raise ExperimentError(f"no such submission module: {root}")
    return graph


def library_modules(graph: dict[str, list[str]]) -> set[str]:
    return {module for module in graph if module.startswith(LIBRARY)}


def library_targets(graph: dict[str, list[str]]) -> list[str]:
    """Library modules that submission code imports directly; Lake builds the rest from these."""
    return sorted({name for module, names in graph.items() if not module.startswith(LIBRARY)
                   for name in names if name in graph and name.startswith(LIBRARY)})


def library_key(root: Path) -> str:
    """Everything the library's compiled files depend on. The manifest pins the library sources."""
    digest = hashlib.sha256(f"{platform.system()} {platform.machine()}\0".encode())
    paths = [root / name for name in KEY_FILES if (root / name).is_file()]
    for name in KEY_TREES:
        paths += [path for path in (root / name).rglob("*") if path.is_file()]
    for path in sorted(paths):
        digest.update(path.relative_to(root).as_posix().encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def fingerprint(store: Path) -> dict:
    """Detect any change to the prebuilt files without rereading about 100 GB.

    A user process cannot set ctime, so a rewrite shows up even if size and mtime are restored.
    """
    digest = hashlib.sha256()
    files = size = 0
    for kind in ARTIFACTS:
        base = library_dir(store, kind)
        for path in sorted(base.rglob("*")):
            info = path.lstat()
            if path.is_dir() and not path.is_symlink():
                continue
            digest.update(f"{path.relative_to(store)}\0{info.st_mode}\0{info.st_ino}\0{info.st_size}\0"
                          f"{info.st_mtime_ns}\0{info.st_ctime_ns}\0".encode())
            files, size = files + 1, size + info.st_size
    return {"files": files, "bytes": size, "sha256": digest.hexdigest()}


def load_store(store: Path, needed: set[str]) -> dict:
    """Return the store's manifest, or refuse a stale, changed or incomplete store."""
    manifest = json.loads((store / "manifest.json").read_text())
    if manifest["key"] != library_key(ROOT):
        raise ExperimentError("prebuilt library was made from different inputs")
    if manifest["fingerprint"] != fingerprint(store):
        raise ExperimentError("prebuilt library files changed after they were built")
    missing = needed - set(manifest["modules"])
    if missing:
        raise ExperimentError(f"prebuilt library lacks {len(missing)} modules, such as {min(missing)}")
    return manifest


@contextmanager
def instrumented(output: Path, store: Path | None = None):
    """Record every verifier stage and, given a store, mount it read-only in every build sandbox."""
    originals = verify.prepare_project, verify.linux_command, verify.run_checked
    prepare_project, linux_command, run_checked = originals
    projects: set[Path] = set()
    stages: list[dict] = []
    output.mkdir(parents=True, exist_ok=True)

    def prepare(trusted, source, project, values, **kwargs):
        started = time.monotonic()
        digest = prepare_project(trusted, source, project, values, **kwargs)
        if store is not None:
            for kind in ARTIFACTS:
                library_dir(project / ".lake" / "build", kind).mkdir(parents=True)
        projects.add(project)
        stages.append({"stage": "staging", "seconds": round(time.monotonic() - started, 1)})
        return digest

    def command(cmd, project, *args, **kwargs):
        argv, env = linux_command(cmd, project, *args, **kwargs)
        # The verifier's isolation probe uses its own empty project, which has no library.
        if store is not None and project in projects:
            split = argv.index("--")
            mounts = [f"BindReadOnlyPaths={library_dir(store, kind)}:"
                      f"{library_dir(project / '.lake' / 'build', kind)}" for kind in ARTIFACTS]
            argv = [*argv[:split], *[arg for mount in mounts for arg in ("-p", mount)], *argv[split:]]
        return argv, env

    def checked(cmd, cwd, env, log, wall_seconds=None, progress_stream=None):
        # The verifier keeps only a 4 MiB tail of a build log, too little to count built modules.
        started = time.monotonic()
        full = output / f"{len(stages):02d}-{log.stem}.log"
        with full.open("wb") as stream:
            code, timed_out = run_checked(cmd, cwd, env, log, wall_seconds, stream)
        stages.append({"stage": log.stem, "seconds": round(time.monotonic() - started, 1),
                       "exit": code, "built": count_built(full)})
        return code, timed_out

    verify.prepare_project, verify.linux_command, verify.run_checked = prepare, command, checked
    try:
        yield stages
    finally:
        verify.prepare_project, verify.linux_command, verify.run_checked = originals


def count_built(log: Path) -> dict[str, int]:
    seen: dict[str, set[str]] = {"library": set(), "solver": set(), "other": set()}
    with log.open(errors="replace") as lines:
        for line in lines:
            match = BUILT.search(line)
            if match:
                name = match[1]
                kind = ("library" if name.startswith(LIBRARY) else
                        "solver" if name == "Solution" or name.startswith("InitECandidate.Solver.") else "other")
                seen[kind].add(name)
    return {kind: len(names) for kind, names in seen.items()}


def sandboxed(project: Path, env: dict, log: Path, command: list[str], hidden: list[Path]) -> None:
    argv, clean = verify.linux_command(verify.limited_lake_command(project, command), project, env, hidden)
    code, timed_out = verify.run_checked(argv, project, clean, log)
    if code != 0 or timed_out:
        raise ExperimentError(f"{log.stem} failed: {log.read_text(errors='replace')[-1200:]}")


def frozen_copy(target: Path) -> None:
    if not verify.freeze_submission(ROOT / "submission", target, ROOT / "verifier" / FROZEN_MANIFEST_NAME):
        raise ExperimentError("the library sources differ from verifier/frozen-submission.json")


def remove_submission_code(source: Path) -> None:
    """Leave only frozen files, so no submission code can run while the library is built."""
    shutil.rmtree(source / "InitECandidate" / "Solver", ignore_errors=True)
    (source / "claim.json").unlink(missing_ok=True)
    (source / "Solution.lean").write_text("")


def prebuild(store: Path, work: Path, output: Path, root_module: str) -> dict:
    if store.exists():
        raise ExperimentError(f"store already exists: {store}")
    work.mkdir(parents=True)
    env = verify.tools_env(ROOT)
    verify.linux_preflight(env)
    started = time.monotonic()
    with instrumented(output) as stages:
        source, project = work / "source", work / "project"
        frozen_copy(source)
        graph = reachable(source, root_module)
        remove_submission_code(source)
        verify.sandbox_probe(env)
        # The claim only fills in a generated file that the library cannot import.
        verify.prepare_project(ROOT, source, project, {"K": "infinity"}, link_source=True)
        sandboxed(project, env, work / "library-build.log",
                  ["lake", "build", *["+" + name for name in library_targets(graph)]], [source])
        build = project / ".lake" / "build"
        modules = sorted(library_modules(graph))
        absent = [name for name in modules
                  if not (build / "lib/lean" / (name.replace(".", "/") + ".olean")).is_file()]
        if absent:
            raise ExperimentError(f"{len(absent)} library modules were not built, such as {absent[0]}")
        for kind in ARTIFACTS:
            library_dir(store, kind).parent.mkdir(parents=True)
            library_dir(build, kind).rename(library_dir(store, kind))
    manifest = {"key": library_key(ROOT), "modules": modules, "fingerprint": fingerprint(store)}
    (store / "manifest.json").write_text(json.dumps(manifest))
    shutil.rmtree(work)
    return {"seconds": round(time.monotonic() - started, 1), "modules": len(modules),
            "artifacts": manifest["fingerprint"], "stages": stages}


def smoke_verify(work: Path) -> dict:
    """Build one small solver module, and prove that the sandbox cannot write to a mounted library."""
    work.mkdir(parents=True)
    env = verify.tools_env(ROOT)
    verify.linux_preflight(env)
    verify.sandbox_probe(env)
    source, project = work / "source", work / "project"
    frozen_copy(source)
    verify.prepare_project(ROOT, source, project, {"K": "infinity"}, link_source=True)
    sandboxed(project, env, work / "candidate-build.log", ["lake", "build", "+" + SMOKE_TARGET], [source])
    return {"status": "smoke_built"}


def write_probe(project: Path, env: dict, log: Path) -> None:
    for kind in ARTIFACTS:
        target = library_dir(project / ".lake" / "build", kind) / "write-probe"
        script = f"import errno,sys\ntry: open({str(target)!r},'w')\nexcept OSError as e: sys.exit(0 if e.errno==errno.EROFS else 3)\nsys.exit(4)"
        argv, clean = verify.linux_command([sys.executable, "-I", "-c", script], project, env, [])
        code, timed_out = verify.run_checked(argv, project, clean, log)
        if code != 0 or timed_out:
            raise ExperimentError(f"the mounted library is not read-only ({kind}, exit {code})")


def full_verify(work: Path) -> dict:
    return verify.verify(argparse.Namespace(local=ROOT / "submission", trusted=ROOT, work=work, hide=[],
                                            structural_only=False, progress=False))


CHECKS = {"smoke": (smoke_verify, "smoke_built"), "build": (run.build_verify, "build_checked"),
          "full": (full_verify, "verified")}


def arm(library: str, check: str, store: Path, work: Path, output: Path) -> dict:
    root_module = SMOKE_TARGET if check == "smoke" else "Solution"
    needed = library_modules(reachable(ROOT / "submission", root_module))
    reuse = library == "reuse"
    if reuse:
        load_store(store, needed)
    verification, accepted = CHECKS[check]
    with instrumented(output, store if reuse else None) as stages:
        started = time.monotonic()
        report = verification(work)
        seconds = round(time.monotonic() - started, 1)
        ok = report["status"] == accepted
        problems = [] if ok else [str(report.get("reason") or report.get("errors") or report["status"])]
        rebuilt = sum(stage.get("built", {}).get("library", 0) for stage in stages)
        expected = 0 if reuse else len(needed)
        if ok and rebuilt != expected:
            problems.append(f"built {rebuilt} library modules, expected {expected}")
        if ok and reuse:
            write_probe(work / "project", verify.tools_env(ROOT), work / "write-probe.log")
    if reuse:
        load_store(store, needed)  # Still intact after submission code ran.
    kept = {key: report[key] for key in ("status", "claim", "score", "contract_sha256", "permitted_axioms", "axioms")
            if key in report}
    shutil.rmtree(work, ignore_errors=True)
    return {"library": library, "check": check, "seconds": seconds, "problems": problems,
            "verdict": kept, "stages": stages, "runner": run.runner()}


def compare(reports: list[Path], minimum_hours: float) -> dict:
    """Pair the clean and reuse reports found in each directory."""
    pairs, problems = [], []
    for directory in reports:
        try:
            clean, reuse = (json.loads((directory / f"{name}.json").read_text()) for name in ("clean", "reuse"))
        except FileNotFoundError as exc:
            problems.append(f"{directory.name}: missing {Path(exc.filename).name}")
            continue
        problems += [f"{directory.name}: {side['library']}: {text}" for side in (clean, reuse) for text in side["problems"]]
        if clean["check"] != reuse["check"]:
            problems.append(f"{directory.name}: arms ran different checks")
        if clean["verdict"] != reuse["verdict"]:
            problems.append(f"{directory.name}: verdicts differ")
        saved = clean["seconds"] - reuse["seconds"]
        pairs.append({"pair": directory.name, "clean_hours": round(clean["seconds"] / 3600, 3),
                      "reuse_hours": round(reuse["seconds"] / 3600, 3), "saved_hours": round(saved / 3600, 3),
                      "saved_percent": round(100 * saved / clean["seconds"], 1)})
    if not pairs:
        problems.append("no complete pairs")
    return {"pairs": pairs, "problems": problems,
            "median_saved_hours": statistics.median(p["saved_hours"] for p in pairs) if pairs else None,
            "passed": not problems and all(p["saved_hours"] >= minimum_hours for p in pairs)}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("prebuild", "arm"):
        sub = commands.add_parser(name)
        sub.add_argument("--check", choices=CHECKS, required=True)
        sub.add_argument("--base", type=Path, default=ROOT / "work" / "library-prebuild")
        if name == "arm":
            sub.add_argument("--library", choices=("clean", "reuse"), required=True)
    sub = commands.add_parser("compare")
    sub.add_argument("reports", type=Path, nargs="+", help="directories holding clean.json and reuse.json")
    sub.add_argument("--minimum-hours", type=float, default=1.0)
    args = parser.parse_args()
    if args.command == "compare":
        summary = compare(args.reports, args.minimum_hours)
        print(json.dumps(summary, indent=2))
        return 0 if summary["passed"] else 1
    if sys.platform != "linux":
        raise SystemExit("builds need the verifier's Linux sandbox; see README.md")
    base = args.base.resolve()
    results = base / "results"
    name = "prebuild" if args.command == "prebuild" else args.library
    try:
        if name == "prebuild":
            report = prebuild(base / "store", base / "work-prebuild", results / name,
                              SMOKE_TARGET if args.check == "smoke" else "Solution")
        else:
            report = arm(name, args.check, base / "store", base / f"work-{name}", results / name)
    except (ExperimentError, verify.VerifyError) as exc:
        report = {"library": name, "check": args.check, "problems": [str(exc)]}
    results.mkdir(parents=True, exist_ok=True)
    (results / f"{name}.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))
    return 1 if report.get("problems") else 0


if __name__ == "__main__":
    raise SystemExit(main())
