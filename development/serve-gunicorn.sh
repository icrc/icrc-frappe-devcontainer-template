#!/bin/bash
# =============================================================================
# Serve the bench with gunicorn, as a production image does, for a load test.
#
# start.sh's server is one process that reloads on every change: it serves one
# request at a time, so it cannot show how requests compete. The defaults are
# those of frappe_docker's backend service, which production images are built
# from.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
    cat <<'EOF'
Usage: serve-gunicorn.sh [-w WORKERS] [--threads N] [-p PORT]

Serve every site of the bench with gunicorn, in the foreground. Ctrl-C, or
stop-bench.sh, stops it.

  -w, --workers N   worker processes. Default 2
  --threads N       threads per worker. Default 4
  -p, --port PORT   default 8001. 8000 is start.sh's
  -h, --help        show this help

Then: ./load-test.sh. Redis and MariaDB are the container's services; start.sh
may run alongside for the background workers, the scheduler and socket.io.
The code is loaded once: restart after a change.
EOF
    return
}

WORKERS=2
THREADS=4
PORT=8001

while [[ $# -gt 0 ]]; do
    case "$1" in
    -h | --help)
        usage
        exit 0
        ;;
    -w | --workers) WORKERS="${2:?$1 needs a value}" && shift ;;
    --threads) THREADS="${2:?$1 needs a value}" && shift ;;
    -p | --port) PORT="${2:?$1 needs a value}" && shift ;;
    *)
        usage >&2
        exit 1
        ;;
    esac
    shift
done

for value in "$WORKERS" "$THREADS" "$PORT"; do
    [[ $value =~ ^[1-9][0-9]*$ ]] || error_exit "Not a number: $value"
done

require_bench
cd "$BENCH_DIR/sites"

log_info "gunicorn on http://localhost:$PORT, $WORKERS workers of $THREADS threads. Ctrl-C to stop."
exec ../env/bin/gunicorn --bind "0.0.0.0:$PORT" \
    --workers "$WORKERS" --threads "$THREADS" --worker-class gthread \
    --worker-tmp-dir /dev/shm --timeout 120 --preload frappe.app:application
