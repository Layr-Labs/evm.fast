#!/usr/bin/env bash
# Run prebuild.py with the process sampler beside it: sampled.sh NAME ARGS...
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
name="$1"; shift
results="${here}/../../work/library-prebuild/results"
mkdir -p "${results}"
python3 "${here}/sample.py" record "${results}/${name}-samples.jsonl" &
sampler=$!
trap 'kill "${sampler}" 2>/dev/null || true' EXIT
status=0
python3 "${here}/prebuild.py" "$@" || status=$?
python3 "${here}/sample.py" summarize "${results}/${name}-samples.jsonl" | tee "${results}/${name}-usage.json"
exit "${status}"
