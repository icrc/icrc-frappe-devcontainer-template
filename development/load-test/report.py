"""Read the results load-test.sh keeps, one folder per run. Standard library
only. Called by load-test.sh, or by hand:

  report.py summary RUN            per request: count, errors, p50/p95/p99, size
  report.py compare BASELINE RUN   p95 and errors per request, against a baseline
  report.py steps RUN...           one line per run: users, throughput, latency

Times are in milliseconds. A run is a folder holding locust_stats.csv and
run.json, which load-test.sh writes.
"""

import csv
import json
import sys
from pathlib import Path

# A request whose p95 moves by more than this, in percent, is flagged. Below
# it, two runs on one laptop differ by noise.
THRESHOLD = 20
AGGREGATED = "Aggregated"


def number(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def read_stats(run):
    """{name: row} from a run's locust_stats.csv."""
    with open(Path(run) / "locust_stats.csv", newline="", encoding="utf-8") as stats:
        return {row["Name"]: row for row in csv.DictReader(stats)}


def read_run(run):
    path = Path(run) / "run.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def error_rate(row):
    count = number(row["Request Count"])
    return 100 * number(row["Failure Count"]) / count if count else 0.0


def table(header, rows):
    widths = [max(len(str(cell)) for cell in column) for column in zip(header, *rows)]
    for line in [header, *rows]:
        print("  ".join(str(cell).ljust(width) if i == 0 else str(cell).rjust(width) for i, (cell, width) in enumerate(zip(line, widths))))


def by_p95(stats):
    """The requests, slowest p95 first, the aggregate last."""
    rows = [row for name, row in stats.items() if name != AGGREGATED]
    rows.sort(key=lambda row: number(row["95%"]), reverse=True)
    return rows + ([stats[AGGREGATED]] if AGGREGATED in stats else [])


def summary(run):
    rows = [
        [
            row["Name"],
            int(number(row["Request Count"])),
            f"{error_rate(row):.1f}%",
            int(number(row["50%"])),
            int(number(row["95%"])),
            int(number(row["99%"])),
            f"{number(row['Requests/s']):.2f}",
            int(number(row["Average Content Size"])),
        ]
        for row in by_p95(read_stats(run))
    ]
    table(["request", "count", "errors", "p50", "p95", "p99", "req/s", "bytes"], rows)
    failures = Path(run) / "locust_failures.csv"
    if failures.exists():
        with open(failures, newline="", encoding="utf-8") as errors:
            rows = [[row["Name"], row["Occurrences"], row["Error"][:120]] for row in csv.DictReader(errors)]
        if rows:
            print()
            table(["failed request", "times", "error"], rows)


def compare(baseline, run):
    """Exit 1 when a request got slower or failed more: a check, not a report."""
    before, after = read_stats(baseline), read_stats(run)
    rows, flagged = [], 0
    for row in by_p95(after):
        name, old = row["Name"], before.get(row["Name"])
        if old is None:
            rows.append([name, "-", int(number(row["95%"])), "new", f"{error_rate(row):.1f}%", ""])
            continue
        was, now = number(old["95%"]), number(row["95%"])
        change = 100 * (now - was) / was if was else 0.0
        worse = change > THRESHOLD or error_rate(row) > error_rate(old)
        flagged += worse and name != AGGREGATED
        rows.append([name, int(was), int(now), f"{change:+.0f}%", f"{error_rate(old):.1f}% > {error_rate(row):.1f}%", "<<" if worse else ""])
    print(f"p95 in ms, {Path(baseline).name} > {Path(run).name}. << marks more than {THRESHOLD}% slower, or more errors.")
    table(["request", "p95 was", "p95 now", "change", "errors", ""], rows)
    gone = sorted(set(before) - set(after))
    if gone:
        print("Not in this run: " + ", ".join(gone))
    return 1 if flagged else 0


def steps(runs):
    rows = []
    for run in runs:
        total = read_stats(run).get(AGGREGATED)
        if total is None:
            continue
        rows.append(
            [
                Path(run).name,
                read_run(run).get("users", "?"),
                f"{number(total['Requests/s']):.2f}",
                int(number(total["50%"])),
                int(number(total["95%"])),
                f"{error_rate(total):.1f}%",
            ]
        )
    print("Throughput that stops rising as users are added is the saturation point.")
    table(["run", "users", "req/s", "p50", "p95", "errors"], rows)


def main(argv):
    command, args = (argv[0], argv[1:]) if argv else ("", [])
    if command == "summary" and len(args) == 1:
        summary(args[0])
    elif command == "compare" and len(args) == 2:
        return compare(*args)
    elif command == "steps" and args:
        steps(args)
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
