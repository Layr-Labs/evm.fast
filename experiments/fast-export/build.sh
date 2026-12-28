#!/usr/bin/env bash
# Build the faster exporter and checker beside the pinned ones, test them, then point the verifier at them.
# Runs after scripts/setup.sh. Every check must pass, or the job stops before the long run.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "${here}/../.." && pwd)"
tools="${root}/verifier/.tools"
results="${root}/work/fast-export/results"
export PATH="${HOME}/.elan/bin:${PATH}"
readonly patch_sha256="355c66d38352d2cad9f6b6a29c2bc24f3b1e633f1679194c517de23bba72d59b"
readonly recheck_sha256="92bca53e65772fee4add7dade7aa0e1a3deb5db7150c9a9f583830d1f4489ad9"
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

echo "building the checker that rechecks on more threads"
echo "${recheck_sha256}  ${here}/recheck.patch" | sha256sum --check
checker_dir="${tools}/comparator-recheck"
rm -rf "${checker_dir}"
mkdir -p "${checker_dir}/.lake"
# Same source as the pinned checker: the committed revision plus the verifier's own patch, then ours.
git -C "${tools}/comparator" archive HEAD | tar -xf - -C "${checker_dir}"
patch -d "${checker_dir}" -p1 --fuzz=0 < "${root}/verifier/patches/comparator-file-spool.patch"
for file in Main.lean Comparator.lean Comparator/ParallelReplay.lean lake-manifest.json; do
  cmp "${tools}/comparator/${file}" "${checker_dir}/${file}"
done
patch -d "${checker_dir}" -p1 --fuzz=0 < "${here}/recheck.patch"
cp "${root}/lean-toolchain" "${checker_dir}/lean-toolchain"
cp -a "${tools}/comparator/.lake/packages" "${checker_dir}/.lake/packages"
( cd "${checker_dir}" && lake build comparator )
checker="${checker_dir}/.lake/build/bin/comparator"
[[ -x "${checker}" ]]

echo "running comparator's test suite with the new checker and exporter"
( cd "${checker_dir}" && COMPARATOR_LEAN4EXPORT="${fast}" lean --run runtests.lean )

# The checker decides how much to run at once from its own memory use. Without that reading it
# would run one check at a time, so make sure the verifier's sandbox settings leave it readable.
systemd-run --user --wait --collect --pipe --quiet -p PrivateUsers=yes -p PrivatePIDs=yes -p ProcSubset=pid \
  -p ProtectSystem=strict -p InaccessiblePaths=/sys cat /proc/self/statm | grep -E '^[0-9]+ [1-9][0-9]* '

sed -i "s|^export COMPARATOR_BIN=.*|export COMPARATOR_BIN=\"${checker}\"|" "${tools}/env.sh"
grep -Fx "export COMPARATOR_BIN=\"${checker}\"" "${tools}/env.sh"
sha256sum "${tools}/comparator/.lake/build/bin/comparator" "${checker}" | tee "${results}/checkers.txt"
echo "the verifier will use the new checker"
