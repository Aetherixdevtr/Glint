"""Glint Release resource comparison. Inputs are three isolated runs per build."""
import csv
from pathlib import Path
from statistics import median
import sys

MIB = 1024 ** 2


def session(file):
    with file.open(newline="") as stream:
        rows = list(csv.DictReader(stream))
    if not rows or rows[0]["phase"] != "warmup":
        raise ValueError(f"{file} missing warmup")
    result = {}
    for phase, last, minimum in (("idle", 120, 600), ("active", 20, 300)):
        samples = [row for row in rows if row["phase"] == phase]
        if [int(r["cycle"]) for r in samples] != list(range(last + 1)):
            raise ValueError(f"{file} incomplete {phase} phase")

        def delta(key):
            return int(samples[-1][key]) - int(samples[0][key])

        if (int(samples[0]["time_ns"]) - int(rows[0]["time_ns"])) < 120e9:
            raise ValueError(f"{file} incomplete warmup")
        elapsed = delta("time_ns") / 1e9
        if elapsed < minimum or elapsed > minimum * 1.3:
            raise ValueError(f"{file} unexpected {phase} duration {elapsed}")
        footprint = [int(r["footprint"]) / MIB for r in samples]
        result[phase] = {
            "duration_s": elapsed,
            "footprint_MiB": median(footprint),
            "rss_MiB": median(int(r["rss"]) / MIB for r in samples),
            "cpu_pct": delta("cpu_ns") / (elapsed * 1e7),
            "wakeups_s": delta("idle_wakes") / elapsed,
            "interrupts_s": delta("interrupts") / elapsed,
            "energy_mJ": delta("energy_nj") / 1e6,
            "avg_mW": delta("energy_nj") / (elapsed * 1e6),
            "child_cpu_ms": delta("child_cpu_ns") / 1e6,
            "end_MiB": footprint[-1],
            "last5_vs_first5_MiB": median(footprint[-5:]) - median(footprint[1:6]),
        }
    return result


def compare(old, new):
    builds = []
    for label, path in (("v0.1", old), ("v0.2", new)):
        runs = [session(Path(path) / f"{i}.csv") for i in range(1, 4)]
        metrics = {}
        for phase in ("idle", "active"):
            metrics[phase] = {key: median(r[phase][key] for r in runs) for key in runs[0][phase]}
            print(label, phase, {k: round(v, 5) for k, v in metrics[phase].items()})
        builds.append(metrics)
    for phase in ("idle", "active"):
        a, b = [build[phase] for build in builds]
        memory = 100 * (b["footprint_MiB"] / a["footprint_MiB"] - 1)
        cpu = b["cpu_pct"] - a["cpu_pct"]
        print(f"{phase}: footprint {memory:+.2f}%, CPU {cpu:+.4f} pp")
        if phase == "idle" and (memory > 10 or cpu > 0.5):
            print("REVIEW: idle threshold exceeded")


if __name__ == "__main__":
    compare(*sys.argv[1:])
