#!/bin/bash
# =============================================================================
# Run a Locust scenario against the bench, headless, and keep its results.
#
# Locust is installed on first use, into a virtualenv of its own on the ~/.cache
# volume, from load-test/requirements.txt, where every package is pinned with
# its hashes. Not in the image, which every project would then carry, and not in
# the bench's virtualenv, whose packages the apps pin.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
    cat <<'EOF'
Usage: load-test.sh [options] [SCENARIO]

Run a Locust scenario headless against the bench, then print the time of each
request, the slow queries of the run, and how it compares with a baseline.

  SCENARIO          a locustfile. Default load-test/default.py. A bare name is
                    looked up in load-test/: ucm means load-test/ucm.py
  -s, --site SITE   default dev.localhost
  -u, --users N     concurrent users. Default 1. A list, 1,5,10,20, runs once
                    per number and then prints where the throughput stops
                    rising
  -r, --rate N      users started per second. Default 1
  -t, --time DUR    length of each run, as Locust takes it: 90s, 5m. Default 2m
  -p, --port PORT   default 8001, where serve-gunicorn.sh serves. 8000 is
                    start.sh's server, one process: use it with one user only
  -n, --name NAME   name of the run. Default the date and the scenario
  -b, --baseline NAME
                    compare with the run NAME, users for users, and exit 1
                    when a request is more than 20% slower at p95 or fails more
  -h, --help        show this help

The users log in as Administrator, with ADMIN_PASSWORD, unless LOAD_TEST_USERS
names a file of logins, one per line, which share LOAD_TEST_PASSWORD. A
scenario may read more: see the top of its file.

Each run is kept in load-test-results/NAME-<users>u: report.html, Locust's CSV
files, slow-queries.tsv, and run.json, the parameters and the commit of every
app. Compare only runs made on one machine, on the same data.

Exit status: 0 on success, 1 when a request failed or got slower than the
baseline, 2 on a bad argument or a server that does not answer.
EOF
    return
}

SITE_NAME=dev.localhost
USERS=1
RATE=1
DURATION=2m
PORT=8001
NAME=""
BASELINE=""
SCENARIO=""

while [[ $# -gt 0 ]]; do
    case "$1" in
    -h | --help)
        usage
        exit 0
        ;;
    -s | --site) SITE_NAME="${2:?$1 needs a value}" && shift ;;
    -u | --users) USERS="${2:?$1 needs a value}" && shift ;;
    -r | --rate) RATE="${2:?$1 needs a value}" && shift ;;
    -t | --time) DURATION="${2:?$1 needs a value}" && shift ;;
    -p | --port) PORT="${2:?$1 needs a value}" && shift ;;
    -n | --name) NAME="${2:?$1 needs a value}" && shift ;;
    -b | --baseline) BASELINE="${2:?$1 needs a value}" && shift ;;
    -*)
        usage >&2
        exit 2
        ;;
    *) SCENARIO="$1" ;;
    esac
    shift
done

LOAD_TEST_DIR="$DEV_DIR/load-test"
RESULTS_DIR="$DEV_DIR/load-test-results"

SCENARIO="${SCENARIO:-default}"
[[ $SCENARIO == */* || $SCENARIO == *.py ]] || SCENARIO="$LOAD_TEST_DIR/$SCENARIO.py"
[[ -f $SCENARIO ]] || { log_error "No scenario at $SCENARIO."; exit 2; }
[[ $USERS =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || { log_error "--users takes a number, or numbers separated by commas: $USERS"; exit 2; }
NAME="${NAME:-$(date +%Y%m%d-%H%M)-$(basename "$SCENARIO" .py)}"
[[ $NAME =~ ^[A-Za-z0-9._-]+$ ]] || { log_error "--name takes letters, digits, dot, dash and underscore: $NAME"; exit 2; }

require_bench
[[ -n ${LOAD_TEST_PASSWORD:-} ]] || require_secret ADMIN_PASSWORD
[[ -f "$BENCH_DIR/sites/$SITE_NAME/site_config.json" ]] || { log_error "No site $SITE_NAME in the bench."; exit 2; }

# The virtualenv is named from the lock file and the Python, so a new pin or a
# rebuild on another FRAPPE_PYTHON installs a fresh one, and the old ones go.
install_locust() {
    local cache="${XDG_CACHE_HOME:-$HOME/.cache}/frappe-load-test" key venv
    key="$({ cat "$LOAD_TEST_DIR/requirements.txt"; python3 --version; } | sha256sum | cut -c1-12)"
    venv="$cache/$key"
    # Installed where it stays: pip writes the virtualenv's path into every
    # script it installs, so a virtualenv cannot be moved. The marker is
    # written last, so an install that stopped halfway is done again.
    if [[ ! -f $venv/.installed ]]; then
        log_info "Installing Locust into $venv, once."
        rm -rf "$cache"
        mkdir -p "$cache"
        python3 -m venv "$venv"
        "$venv/bin/pip" install --quiet --disable-pip-version-check \
            --require-hashes --no-deps --only-binary=:all: \
            -r "$LOAD_TEST_DIR/requirements.txt" || { rm -rf "$venv"; log_error "Locust did not install."; exit 2; }
        touch "$venv/.installed"
    fi
    LOCUST_VENV="$venv"
    return
}

# One statement as root on MariaDB, tab-separated, without the column names
# unless the second argument is --column-names. The password goes through the
# environment, not argv, where ps would show it.
db_query() {
    local sql="$1" names="${2:---skip-column-names}"
    MYSQL_PWD="$DB_ROOT_PASSWORD" mariadb -h "$DB_HOST" -u "$DB_ROOT_USER" -B "$names" -e "$sql"
    return
}

# The queries of the site's database that took longer than long_query_time
# since START, slowest first. The template turns the slow query log on in
# docker-compose.yml, written to the mysql.slow_log table.
slow_queries() {
    local start="$1" run="$2" db logging count
    if [[ -z ${DB_ROOT_PASSWORD:-} ]]; then
        log_warn "No DB_ROOT_PASSWORD: no slow queries."
        return
    fi
    db="$("$LOCUST_VENV/bin/python" -c 'import json,sys; print(json.load(open(sys.argv[1]))["db_name"])' "$BENCH_DIR/sites/$SITE_NAME/site_config.json")"
    logging="$(db_query 'SELECT CONCAT(@@slow_query_log, " ", @@log_output, " ", @@long_query_time)')"
    # MariaDB 11 says ON where older releases say 1; log_output is a list.
    local on='^(1|ON) ([A-Z]+,)*TABLE[ ,]'
    if [[ ! $logging =~ $on ]]; then
        log_warn "The slow query log is off or not a table ($logging): recreate the mariadb service to apply docker-compose.yml."
        return
    fi
    db_query "SELECT query_time, rows_examined, rows_sent,
            LEFT(REPLACE(CONVERT(sql_text USING utf8mb4), '\n', ' '), 400) AS query
        FROM mysql.slow_log WHERE db = '$db' AND start_time >= '$start'
        ORDER BY query_time DESC LIMIT 50" --column-names >"$run/slow-queries.tsv"
    count="$(db_query "SELECT COUNT(*) FROM mysql.slow_log WHERE db = '$db' AND start_time >= '$start'")"
    log_info "$count queries over ${logging##* } s, the slowest in $run/slow-queries.tsv"
    if [[ $count -gt 0 ]]; then
        head -6 "$run/slow-queries.tsv" | cut -c1-200
    fi
    return
}

# What the run was made on, so that two runs are compared knowingly.
write_run_json() {
    local run="$1" users="$2"
    SITE="$SITE_NAME" USERS="$users" RATE="$RATE" DURATION="$DURATION" PORT="$PORT" SCENARIO="$SCENARIO" \
        "$LOCUST_VENV/bin/python" - "$BENCH_DIR/apps" "$run/run.json" <<'EOF'
import json, os, subprocess, sys
from pathlib import Path
apps, out = Path(sys.argv[1]), sys.argv[2]
commits = {}
for app in sorted(apps.iterdir()):
    head = subprocess.run(["git", "-C", str(app), "rev-parse", "--short", "HEAD"], capture_output=True, text=True)
    if head.returncode == 0:
        commits[app.name] = head.stdout.strip()
keys = ("SITE", "USERS", "RATE", "DURATION", "PORT", "SCENARIO")
run = {key.lower(): os.environ[key] for key in keys} | {"commits": commits}
run["users"] = int(run["users"])
Path(out).write_text(json.dumps(run, indent=2) + "\n", encoding="utf-8")
EOF
    return
}

URL="http://127.0.0.1:$PORT"
if ! curl -fsS -o /dev/null --max-time 10 -H "X-Frappe-Site-Name: $SITE_NAME" "$URL/api/method/ping"; then
    log_error "Nothing answers for $SITE_NAME on $URL. Start ./serve-gunicorn.sh, or ./start.sh with -p 8000."
    exit 2
fi

install_locust
export LOAD_TEST_SITE="$SITE_NAME"
export PYTHONPATH="$LOAD_TEST_DIR${PYTHONPATH:+:$PYTHONPATH}"

status=0
runs=()
IFS=, read -ra steps <<<"$USERS"
for users in "${steps[@]}"; do
    run="$RESULTS_DIR/$NAME-${users}u"
    [[ -e $run ]] && { log_error "$run exists: choose another --name."; exit 2; }
    mkdir -p "$run"
    runs+=("$run")
    write_run_json "$run" "$users"

    log_info "$(basename "$SCENARIO"): $users users for $DURATION on $URL, $SITE_NAME"
    start="$(db_query 'SELECT NOW()' 2>/dev/null || true)"
    "$LOCUST_VENV/bin/locust" -f "$SCENARIO" --headless --only-summary \
        --users "$users" --spawn-rate "$RATE" --run-time "$DURATION" --stop-timeout 10 \
        --host "$URL" --csv "$run/locust" --html "$run/report.html" \
        --loglevel WARNING --logfile "$run/locust.log" >"$run/locust.out" 2>&1 || status=1

    # No statistics: Locust did not run at all. Its own words say why.
    if [[ ! -f $run/locust_stats.csv ]]; then
        tail -20 "$run/locust.out" >&2
        log_error "Locust did not run: see above, and $run/locust.log."
        exit 2
    fi

    "$LOCUST_VENV/bin/python" "$LOAD_TEST_DIR/report.py" summary "$run"
    [[ -n $start ]] && slow_queries "$start" "$run"
    if [[ -n $BASELINE ]]; then
        if [[ -d "$RESULTS_DIR/$BASELINE-${users}u" ]]; then
            "$LOCUST_VENV/bin/python" "$LOAD_TEST_DIR/report.py" compare "$RESULTS_DIR/$BASELINE-${users}u" "$run" || status=1
        else
            log_warn "No baseline run $BASELINE-${users}u to compare with."
        fi
    fi
    log_info "Report: $run/report.html"
    echo
done

[[ ${#runs[@]} -gt 1 ]] && "$LOCUST_VENV/bin/python" "$LOAD_TEST_DIR/report.py" steps "${runs[@]}"
[[ $status -eq 0 ]] || log_warn "A request failed or got slower: see above, and locust_failures.csv."
exit "$status"
