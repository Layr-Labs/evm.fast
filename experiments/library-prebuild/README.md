# Library prebuild experiment

**Question:** how much time does an EVM.fast verification save if the frozen proof library is
built once and reused, and where does the rest of the time go?

In six successful runs from 13 to 21 December 2026 the library finished building after 1.7–1.8
hours, all building ended after 4.3–4.6 hours, and the verdict came after 15.4–18.9 hours.
Reuse can therefore save about 9–12% of a run at most.

**Test branch only.** It replaces `benchmark.yml` and must never be merged. It does not change
`verifier/` or `scripts/`, so it measures the current verifier and hits the existing cache.

## How it works

1. `prebuild` checks the library against `verifier/frozen-submission.json`, removes all
   submission code, and builds the library in the verifier's own sandbox.
2. `arm --library clean` runs the verifier as it is today.
3. `arm --library reuse` does the same with the prebuilt files mounted read-only.

A reuse arm fails if the inputs changed, the library lacks a module, any library module was
rebuilt, the mount was writable, or the files changed while submission code ran.
`sample.py` records CPU and memory from outside to split the final check into export,
single-threaded work and proof checking. Its split is inferred from CPU use.

## Stages

| Stage | What runs | Expected runner-hours |
|---|---|---:|
| `smoke` | One small solver module, both arms | under 1, not yet timed |
| `pairs` | Three jobs, each with its own prebuild and one build-only pair | about 28 |
| `full` | Prebuild, then one complete verification with reuse | about 19 |

Run `smoke` first. Dispatching needs approval from whoever pays for the runners:

    gh workflow run benchmark.yml --ref test/library-prebuild -f stage=smoke

After `pairs`, download the artifacts and apply the decision rule. It passes only if every pair
saves at least one hour and both arms agree on the verdict:

    python3 experiments/library-prebuild/prebuild.py compare pair-1 pair-2 pair-3

For `full`, compare `reuse.json` with the verdict and claim of a normal run of the same submission.

## Not covered

- Rejected submissions. Add one before considering this for scored runs.
- Moving the prebuilt files between machines. Here they stay on one disk, so restore time is zero.
- Whether Yukon reacts to a manual run of `benchmark.yml`. Confirm that before dispatching.

## Local tests

    python3 -m unittest discover -s experiments/library-prebuild -v

They need no Linux sandbox. One test uses the pinned Lean toolchain and is skipped without it.

    python3 experiments/library-prebuild/local_check.py

This one uses 81 real library files and a tiny solver module of its own, so it runs without root and
without the memory that real solver modules need. It takes about 5 minutes once `lake build InitE` is
done, and about 26 GB of disk where files cannot be cloned. It checks that Lake accepts the moved
library, rebuilds only changed solver code, and refuses changed library sources.
