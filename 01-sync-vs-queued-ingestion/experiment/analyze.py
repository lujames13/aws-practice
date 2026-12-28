# /// script
# requires-python = ">=3.11"
# dependencies = ["matplotlib>=3.9"]
# ///
"""Turn raw/ into sanitized results/: summary.json, results.md and timeline.png."""
import csv
import json
import statistics
from collections import Counter, defaultdict
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = Path(__file__).parent
RAW, RESULTS = HERE / "raw", HERE / "results"
PATHS = ("direct", "queued")
COLORS = {"direct": "#c2410c", "queued": "#1d4ed8"}
# Set before any run. The second half of the spike starts after 90 s, about when
# DynamoDB's banked burst capacity (25 x 300 units) should be running out.
PHASES = ("baseline", "spike 1st half", "spike 2nd half", "recovery")


def percentile(values, q):
    """Nearest-rank percentile."""
    ordered = sorted(values)
    return ordered[max(0, -(-len(ordered) * q // 100) - 1)] if ordered else None


def load_run(name):
    rows = []
    with open(RAW / f"{name}.csv") as file:
        for id_, sent, elapsed, status, duration in csv.reader(file):
            rows.append((id_, int(sent), int(elapsed) / 1000, int(status), float(duration)))
    return rows


def phase_of(elapsed, scale):
    edges = (30 * scale, 120 * scale, 210 * scale)
    return PHASES[sum(elapsed >= edge for edge in edges)]


def load_items(path):
    with open(RAW / f"items-{path}.csv") as file:
        return {id_: (int(sent), int(stored)) for id_, sent, stored in csv.reader(file)}


def analyse_run(name, items, scale):
    queued = name.endswith("queued")
    rows = load_run(name)
    accepted = {row[0] for row in rows if 200 <= row[3] < 300}
    stored = {row[0]: items[row[0]] for row in rows if row[0] in items}
    phases = {}
    for phase in PHASES:
        subset = [r for r in rows if phase_of(r[2], scale) == phase]
        ok = [r for r in subset if 200 <= r[3] < 300]
        if queued:
            delays = [(stored[r[0]][1] - r[1]) / 1000 for r in ok if r[0] in stored]
        else:
            # stored_at is taken before any database retry, so use the response time:
            # the direct path answers only once the item is stored.
            delays = [r[4] / 1000 for r in ok if r[0] in stored]
        phases[phase] = {
            "requests": len(subset),
            "error_rate_pct": 100 * (1 - len(ok) / len(subset)) if subset else None,
            "latency_ms": {f"p{q}": percentile([r[4] for r in subset], q) for q in (50, 95, 99)},
            "accepted_latency_ms": {f"p{q}": percentile([r[4] for r in ok], q) for q in (50, 95, 99)},
            "stored_after_s": {f"p{q}": percentile(delays, q) for q in (50, 95, 99)},
        }
    spike_end = max(r[1] for r in rows if r[2] < 210 * scale)
    summary = json.loads((RAW / f"{name}.json").read_text())
    last_stored = max(t[1] for t in stored.values())
    draining = sum(t[1] > spike_end for t in stored.values())
    drain_s = (last_stored - spike_end) / 1000
    return {
        "requests": len(rows),
        "not_sent_by_load_generator": summary["dropped"],
        "rejected": len(rows) - len(accepted),
        "status_codes": dict(Counter(str(r[3]) for r in rows)),
        "accepted": len(accepted),
        "accepted_but_not_stored": len(accepted - stored.keys()),
        "stored": len(stored),
        "drain_after_spike_s": drain_s if queued else None,
        "drain_rate_per_s": draining / drain_s if queued else None,
        "phases": phases,
    }, rows


def spread(values, digits=0):
    """Median of the rounds, with min and max when they differ."""
    values = [v for v in values if v is not None]
    if not values:
        return "n/a"
    middle, low, high = (f"{v:,.{digits}f}" for v in (statistics.median(values), min(values), max(values)))
    return middle if low == high else f"{middle} ({low} to {high})"


def report(runs, limits):
    lines = ["Each cell is the median of the rounds, with the range in brackets.", ""]
    lines += ["| Phase | Path | Error rate % | p50 ms | p95 ms | p99 ms | Stored after, p99 s |",
              "|---|---|---|---|---|---|---|"]
    for phase in PHASES:
        for path in PATHS:
            cells = [r["phases"][phase] for r in runs[path]]
            lines.append(
                f"| {phase} | {path} | {spread([c['error_rate_pct'] for c in cells], 1)} | "
                + " | ".join(spread([c["latency_ms"][p] for c in cells]) for p in ("p50", "p95", "p99"))
                + f" | {spread([c['stored_after_s']['p99'] for c in cells], 1)} |"
            )
    lines += ["", "Accepted requests only, spike 2nd half:", ""]
    lines += ["| Path | p50 ms | p95 ms | p99 ms |", "|---|---|---|---|"]
    for path in PATHS:
        cells = [r["phases"]["spike 2nd half"]["accepted_latency_ms"] for r in runs[path]]
        lines.append(f"| {path} | " + " | ".join(spread([c[p] for c in cells]) for p in ("p50", "p95", "p99")) + " |")
    lines += ["", "| Per round | direct | queued |", "|---|---|---|"]
    for label, key, digits in (
        ("Requests sent", "requests", 0),
        ("Rejected", "rejected", 0),
        ("Accepted", "accepted", 0),
        ("Accepted but never stored", "accepted_but_not_stored", 0),
        ("Queue drain time after the spike, s", "drain_after_spike_s", 0),
        ("Items stored per second while draining", "drain_rate_per_s", 1),
        ("Not sent by the load generator", "not_sent_by_load_generator", 0),
    ):
        lines.append(f"| {label} | " + " | ".join(spread([r[key] for r in runs[p]], digits) for p in PATHS) + " |")
    lines += ["", "| Limits over the whole experiment | direct | queued |", "|---|---|---|"]
    for label, key in (
        ("DynamoDB write throttle events", "dynamodb_write_throttle_events"),
        ("Lambda throttles", "lambda_throttles"),
        ("Lambda errors", "lambda_errors"),
        ("Peak Lambda concurrency", "lambda_max_concurrency"),
    ):
        lines.append(f"| {label} | " + " | ".join(f"{limits[p][key]:,.0f}" for p in PATHS) + " |")
    lines += ["", f"Account Lambda concurrency limit: {limits['account_lambda_concurrency_limit']:,}. "
              f"Messages in the dead-letter queue: {limits['dlq_messages']}."]
    return "\n".join(lines) + "\n"


def draw(rows_by_path, depth, scale):
    figure, axes = plt.subplots(3, 1, figsize=(10, 9), sharex=True)
    bucket = 5
    for path, rows in rows_by_path.items():
        start = min(r[1] for r in rows)  # the paths run in turn, so align their starts
        latency, failed = defaultdict(list), defaultdict(list)
        for _, sent, _, status, duration in rows:
            slot = (sent - start) // (bucket * 1000) * bucket
            latency[slot].append(duration)
            failed[slot].append(not 200 <= status < 300)
        slots = sorted(latency)
        axes[0].plot(slots, [percentile(latency[s], 95) for s in slots], color=COLORS[path], label=path)
        axes[1].plot(slots, [100 * statistics.mean(failed[s]) for s in slots], color=COLORS[path], label=path)
    start = min(r[1] for r in rows_by_path["queued"])
    axes[2].plot([(t - start) / 1000 for t, _ in depth], [n for _, n in depth], color=COLORS["queued"])
    axes[0].set_ylabel("p95 latency, ms")
    axes[1].set_ylabel("Rejected, %")
    axes[2].set_ylabel("Messages waiting")
    axes[2].set_xlabel("Seconds since the start of each path's run")
    axes[0].legend(frameon=False)
    for axis in axes:
        axis.axvspan(30 * scale, 210 * scale, color="#94a3b8", alpha=0.18, lw=0)
        axis.set_ylim(bottom=0)
        axis.spines[["top", "right"]].set_visible(False)
        axis.grid(axis="y", alpha=0.3)
    axes[0].set_title("Round 1. Shaded: 100 requests/s spike", loc="left")
    figure.tight_layout()
    figure.savefig(RESULTS / "timeline.png", dpi=130, metadata={"Software": None})


def main():
    RESULTS.mkdir(exist_ok=True)
    rounds = sorted(int(p.name[1:].split("-")[0]) for p in RAW.glob("r*-direct.csv"))
    items = {path: load_items(path) for path in PATHS}
    scale = max(r[2] for r in load_run(f"r{rounds[0]}-direct")) / 240
    scale = 1 if scale > 0.95 else scale
    runs, first = {path: [] for path in PATHS}, {}
    for number in rounds:
        for path in PATHS:
            result, rows = analyse_run(f"r{number}-{path}", items[path], scale)
            runs[path].append(result)
            first.setdefault(path, rows)
    limits = json.loads((RAW / "limits.json").read_text())
    with open(RAW / f"r{rounds[0]}-depth.csv") as file:
        depth = [(int(t), int(n)) for t, n in csv.reader(file)]
    (RESULTS / "summary.json").write_text(json.dumps({"rounds": runs, "limits": limits}, indent=2) + "\n")
    (RESULTS / "results.md").write_text(report(runs, limits))
    draw(first, depth, scale)
    print(report(runs, limits))


if __name__ == "__main__":
    main()
