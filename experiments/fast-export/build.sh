#!/usr/bin/env bash
# Build the faster exporter beside the pinned one, test it, then point the verifier at it.
# Runs after scripts/setup.sh. Every check must pass, or the job stops before the long run.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "${here}/../.." && pwd)"
tools="${root}/verifier/.tools"
results="${root}/work/fast-export/results"
export PATH="${HOME}/.elan/bin:${PATH}"
readonly patch_sha256="355c66d38352d2cad9f6b6a29c2bc24f3b1e633f1679194c517de23bba72d59b"
readonly exporter_rev="15f6055e299ad5b89345e533cc2192f4cc00f659"

mkdir -p "${results}"
# shellcheck disable=SC1091
source "${tools}/env.sh"
pinned="${COMPARATOR_LEAN4EXPORT}"
source_dir="${tools}/comparator/.lake/packages/lean4export"
fast_dir="${tools}/lean4export-fast"
fast="${fast_dir}/.lake/build/bin/lean4export"

echo "${patch_sha256}  ${here}/fast-export.patch" | sha256sum --check
[[ "$(git -C "${source_dir}" rev-parse HEAD)" == "${exporter_rev}" ]]
rm -rf "${fast_dir}"
mkdir "${fast_dir}"
# The committed source only: no build output from the pinned exporter is reused.
git -C "${source_dir}" archive "${exporter_rev}" | tar -xf - -C "${fast_dir}"
patch -d "${fast_dir}" -p1 --fuzz=0 < "${here}/fast-export.patch"
# The verifier builds every Lean tool with the project's exact release.
cp "${root}/lean-toolchain" "${fast_dir}/lean-toolchain"
( cd "${fast_dir}" && lake build lean4export && lake test )
[[ -x "${fast}" ]]
if cmp -s "${pinned}" "${fast}"; then echo 'the new exporter is the pinned one' >&2; exit 1; fi

echo "comparing both exporters on the real challenge statement"
export_with() {  # exporter output
  ( cd "${root}" && LEAN_ABORT_ON_PANIC=1 lake env "$1" InitE -- \
      InitE.Certificate InitE.certificate_of_exact_behaviour > "$2" )
}
scratch="$(mktemp -d "${root}/work/fast-export/compare-XXXXXX")"
trap 'rm -rf "${scratch}"' EXIT
time export_with "${pinned}" "${scratch}/pinned"
time export_with "${fast}" "${scratch}/fast"
cmp "${scratch}/pinned" "${scratch}/fast"
[[ "$(wc -l < "${scratch}/fast")" -gt 1000 ]]
wc -c "${scratch}/pinned" "${scratch}/fast"

echo "running comparator's test suite with the new exporter"
( cd "${tools}/comparator" && COMPARATOR_LEAN4EXPORT="${fast}" lean --run runtests.lean )

# verify.py reads the tool paths from this file.
sed -i "s|^export COMPARATOR_LEAN4EXPORT=.*|export COMPARATOR_LEAN4EXPORT=\"${fast}\"|" "${tools}/env.sh"
grep -Fx "export COMPARATOR_LEAN4EXPORT=\"${fast}\"" "${tools}/env.sh"
sha256sum "${pinned}" "${fast}" "${fast_dir}/Export.lean" | tee "${results}/exporters.txt"
echo "the verifier will use the new exporter"
