#!/usr/bin/env bash
# One complete, normal verification, with a process sampler beside it.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "${here}/../.." && pwd)"
results="${root}/work/fast-export/results"
grep -q '^export COMPARATOR_LEAN4EXPORT=".*/lean4export-fast/' "${root}/verifier/.tools/env.sh" || {
  echo 'the verifier does not point at the new exporter; run build.sh first' >&2; exit 1; }
grep -q '^export COMPARATOR_BIN=".*/comparator-recheck/' "${root}/verifier/.tools/env.sh" || {
  echo 'the verifier does not point at the new checker; run build.sh first' >&2; exit 1; }
mkdir -p "${results}"
python3 "${here}/sample.py" record "${results}/samples.jsonl" &
sampler=$!
finish() {
  kill "${sampler}" 2>/dev/null || true
  python3 "${here}/sample.py" summarize "${results}/samples.jsonl" | tee "${results}/usage.json" || true
  cp "${root}/scripts/score.json" "${results}/result.json" 2>/dev/null || true
}
trap finish EXIT
cd "${root}"
INIT_E_VERIFICATION=comparator python3 scripts/run.py
