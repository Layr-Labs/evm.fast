#!/usr/bin/env bash
# Run one step inside the verifier VM that scripts/blacksmith.sh started: guest.sh build | full | collect
set -euo pipefail
vm="${RUNNER_TEMP:?This entry point runs in GitHub Actions}/evm-verifier-vm"
guest() {
  # shellcheck disable=SC2029 # Callers supply only fixed commands.
  ssh -i "${vm}/key" -p 2222 -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=15 \
    -o ServerAliveCountMax=4 -o StrictHostKeyChecking=accept-new \
    -o UserKnownHostsFile="${vm}/known_hosts" ubuntu@127.0.0.1 "$@"
}
case "${1:-}" in
  build|full)
    guest "cd /srv/evm-benchmark && sudo -u evm -H env PATH=/srv/evm/.elan/bin:/usr/local/bin:/usr/bin:/bin XDG_RUNTIME_DIR=/run/user/\$(id -u evm) bash experiments/fast-export/$1.sh" ;;
  collect)
    mkdir -p results
    guest 'sudo tar -C /srv/evm-benchmark/work/fast-export/results -cf - .' | tar -xf - -C results ;;
  *) echo 'Usage: guest.sh build | full | collect' >&2; exit 2 ;;
esac
