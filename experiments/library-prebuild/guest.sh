#!/usr/bin/env bash
# Run one experiment step inside the verifier VM that scripts/blacksmith.sh started.
#   guest.sh prebuild CHECK | arm LIBRARY CHECK | collect DIRECTORY
set -euo pipefail
vm="${RUNNER_TEMP:?This entry point runs in GitHub Actions}/evm-verifier-vm"
guest() {
  # shellcheck disable=SC2029 # Arguments are validated below.
  ssh -i "${vm}/key" -p 2222 -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=15 \
    -o ServerAliveCountMax=4 -o StrictHostKeyChecking=accept-new \
    -o UserKnownHostsFile="${vm}/known_hosts" ubuntu@127.0.0.1 "$@"
}
step() {
  local name="$1"; shift
  # Start every step with a cold page cache, so the second arm gains nothing from the first.
  guest 'sync; sudo sysctl -q vm.drop_caches=3'
  guest "cd /srv/evm-benchmark && sudo -u evm -H env PATH=/srv/evm/.elan/bin:/usr/local/bin:/usr/bin:/bin XDG_RUNTIME_DIR=/run/user/\$(id -u evm) bash experiments/library-prebuild/sampled.sh ${name} $*"
}
check() { case "$1" in smoke|build|full) ;; *) echo "unknown check: $1" >&2; exit 2 ;; esac; }

case "${1:-}" in
  prebuild) check "${2:-}"; step prebuild prebuild --check "$2" ;;
  arm)
    case "${2:-}" in clean|reuse) ;; *) echo 'library must be clean or reuse' >&2; exit 2 ;; esac
    check "${3:-}"; step "$2" arm --library "$2" --check "$3" ;;
  collect)
    mkdir -p "${2:?}"
    guest 'sudo tar -C /srv/evm-benchmark/work/library-prebuild/results -cf - .' | tar -xf - -C "$2" ;;
  *) echo 'Usage: guest.sh prebuild CHECK | arm LIBRARY CHECK | collect DIRECTORY' >&2; exit 2 ;;
esac
