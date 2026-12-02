#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Collect one cold trial in the guest. Each trial starts in an unused boot."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import statistics
import subprocess
import time

HERE = Path(__file__).resolve().parent
STATS = Path("/sys/kernel/debug/kdlock_stats")
COUNTERS = ("delegation", "delegated", "handback", "nested_delegated", "hb_region",
            "done_in_region", "plain")
TARGET = {"setfd": "set_close_on_exec", "mmap1": "vm_mmap_pgoff"}


def sample():
    begin = time.monotonic()
    values = dict(line.split() for line in STATS.read_text().splitlines()
                  if line and not line.startswith("#"))
    return dict(begin=begin, end=time.monotonic(),
                **{key: int(values[key]) for key in COUNTERS})


def plateau(rows, epoch):
    # Non-overlapping five-interval means. The first tick includes worker startup.
    blocks = []
    for i in range(1, len(rows) - 4, 5):
        start, end = rows[i - 1]["tick"], rows[i + 4]["tick"]
        count = sum(row["ops"] for row in rows[i:i + 5])
        blocks.append((start - epoch, count / (end - start)))
    if len(blocks) < 6:
        return None
    reference = statistics.median(rate for _, rate in blocks[-6:])
    suffix = []
    for start, rate in reversed(blocks):
        if reference <= 0 or abs(rate / reference - 1) > 0.05:
            break
        suffix.append(start)
    return suffix[-1] if len(suffix) >= 6 else None


def report(rows, base, pubs, epoch):
    """Aggregate counters identify this root only during a single-site, nonnested trial."""
    last = rows[-1]
    sites = sorted({p["site"] for p in pubs})
    single = len(sites) == 1 and last["nested_delegated"] == base["nested_delegated"]
    before = base["begin"]
    completion = None
    for row in rows:
        if row["delegated"] > base["delegated"]:
            if single:
                completion = [max(0.0, before - epoch), row["end"] - epoch]
            break
        before = row["begin"]
    first = pubs[0] if pubs else None
    return dict(published_sites=sites, successful_loads=len(pubs),
                first_publication_s=([first["begin"] - epoch, first["end"] - epoch]
                                     if first else None),
                first_observed_root_completion_s=completion,
                single_root_attribution=single,
                first_code_bytes=first["code_bytes"] if first else None,
                last_code_bytes=pubs[-1]["code_bytes"] if pubs else None,
                sustained_throughput_since_s=plateau(rows, epoch),
                system_deltas={k: last[k] - base[k] for k in COUNTERS if k != "delegation"})


def trial(args):
    out = args.output.resolve()
    binary = args.binary.resolve(strict=True)
    initial = sample()
    config = Path("/boot/config-" + os.uname().release)
    if "CONFIG_KDLOCK_STATS=y" not in config.read_text().splitlines():
        raise RuntimeError("an instrumented kernel is required")
    if any(initial[k] for k in ("delegation", "delegated", "handback", "nested_delegated")):
        raise RuntimeError("this trial requires the first JIT daemon of a fresh boot")
    out.mkdir(parents=True, exist_ok=False)
    (out / "allow.txt").write_text(TARGET[args.case] + "\n")
    repo = HERE.parents[3]
    hashes = {str(p): hashlib.sha256(p.read_bytes()).hexdigest()
              for p in (binary, repo / "jit/kd_daemon.py", repo / "jit/kdjit/translator.py")}
    metadata = dict(kernel=os.uname().release, build=os.uname().version, case=args.case,
                    boot=Path("/proc/sys/kernel/random/boot_id").read_text().strip(),
                    workers=64, seconds=args.seconds, binary=str(binary), sha256=hashes)
    (out / "metadata.json").write_text(json.dumps(metadata, indent=2) + "\n")
    pubs_file = out / "publications.jsonl"
    env = {k: v for k, v in os.environ.items() if not k.startswith("KD_")}
    with (out / "daemon.log").open("w") as log:
        cmd = [args.python, "-u", str(HERE / "observe.py"), str(pubs_file),
               "--state", "", "--allow", str(out / "allow.txt")]
        daemon = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT, env=env)
        try:
            deadline = time.monotonic() + 60
            while not sample()["delegation"]:
                if daemon.poll() is not None or time.monotonic() >= deadline:
                    raise RuntimeError("daemon did not enable delegation")
                time.sleep(0.1)
            base = sample()
            if base["delegated"] or base["handback"] or pubs_file.stat().st_size:
                raise RuntimeError("image or delegation activity before the workload")
            rows = []
            cmd = ["timeout", "-k", "10", str(args.seconds + 65), "stdbuf", "-oL",
                   str(binary), "-n", "32", "-t", "64", "-s", str(args.seconds)]
            with (out / "workload.log").open("w") as raw, (out / "windows.jsonl").open("w") as trace:
                epoch = time.monotonic()
                trace.write(json.dumps(dict(epoch=epoch, baseline=base)) + "\n")
                with subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                      text=True) as work:
                    for line in work.stdout:
                        tick = time.monotonic()
                        raw.write(line)
                        found = re.match(r"^min:\d+ max:\d+ total:(\d+)", line)
                        if found:
                            row = dict(tick=tick, ops=int(found.group(1)), **sample())
                            rows.append(row)
                            trace.write(json.dumps(row) + "\n")
                    if work.wait() or not rows:
                        raise RuntimeError("incomplete workload output")
                if daemon.poll() is not None:
                    raise RuntimeError("daemon exited during the workload")
        finally:
            if daemon.poll() is None:
                daemon.send_signal(signal.SIGINT)
            daemon.wait(timeout=120)
    if daemon.returncode:
        raise RuntimeError("daemon did not exit normally")
    pubs = [json.loads(line) for line in pubs_file.read_text().splitlines()]
    if any(p["begin"] < epoch for p in pubs):
        raise RuntimeError("publication started before workload launch")
    # A rebuild can finish after the last measurement. Retain it only in the raw trace.
    pubs = [p for p in pubs if p["end"] <= rows[-1]["end"]]
    summary = report(rows, base, pubs, epoch)
    (out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=TARGET)
    parser.add_argument("binary", type=Path, help="will-it-scale binary for this case")
    parser.add_argument("output", type=Path, help="new output directory")
    parser.add_argument("--seconds", type=int, default=600)
    parser.add_argument("--python", default="/root/kdvenv/bin/python")
    args = parser.parse_args()
    if args.seconds < 60:
        parser.error("use at least 60 seconds to estimate the terminal throughput")
    trial(args)
