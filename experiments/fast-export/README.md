# Faster exporter and recheck experiment

**Question:** how much runner time do a faster `lean4export` and a checker that uses more threads save on one
complete verification?

**The exporter alone:** run 52166838897, 27 December 2026, took 9.06 hours instead of 13.53. The final check took
5.41 hours instead of 10.20. The next run adds the checker.

**Test branch only.** It replaces `benchmark.yml` and must never be merged. `verifier/`, `scripts/`
and the submission are unchanged, so it runs the current verifier and hits the existing cache.

`fast-export.patch` applies to `lean4export` at `15f6055`. It numbers expressions bottom-up
instead of comparing whole terms, and writes its output directly.

`recheck.patch` applies to the checker after the verifier's own patch. The pinned checker runs at most two "heavy"
checks at once. The changed one uses 12 threads while memory is low. Above 64 GiB it stops the newest check and redoes
it later. Every declaration still passes the same kernel check, and a stopped one never counts as checked.

## How it works

1. `build.sh` builds the patched exporter beside the pinned one. It stops the job unless both give
   identical output for the challenge statement, and the comparator's own tests pass. It then builds
   and tests the changed checker the same way.
2. `full.sh` runs one normal verification with the patched exporter and checker. `sample.py` records CPU and
   memory from outside, to separate export time from the rest.
3. `compare.py` compares the job log with that of a normal run.

The baseline is the normal run of the same submission, 97ad51db: run 51920742328, 26 December 2026.
It took 13.6 hours, 10.2 of them in the final check. Two normal runs of near-identical earlier
submissions differed by 1.3% in the final check.

`watch_exec.py` records, from outside the sandbox, why the kernel refuses to start a program. The
first full run (52051609493) stopped in the build because Lean could no longer be started, as did
five earlier submissions, and their logs leave out the reason. Results are in `exec-watch/`.

## Running it

It uses a paid runner and needs approval from whoever pays:

    gh workflow run benchmark.yml --ref test/fast-export -f stage=full

`stage=check` does step 1 only. `full` starts with the same checks.

## Not covered

- Output identity on the full proof. The run compares the verdict, claim, statement and axioms.
- Rejected submissions, and more than one timed run.
