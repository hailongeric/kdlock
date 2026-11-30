#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""fin_tables.py [TAG]: the tables of the final file-lock-list nano run
(ncs_final.sh): throughput, ratios, latency, cache lines, ablation; markdown
on stdout. Reads TAG.jsonl, TAG-lat.jsonl, TAG-pmu.txt, TAG-abl.jsonl next
to this script."""
import collections
import json
import os
import sys

D = os.path.dirname(os.path.abspath(__file__))
T = sys.argv[1] if len(sys.argv) > 1 else "fin1"
FAM = ["spin", "mutex", "rwlock", "rwsem"]
BE = ["native", "kd", "tclock", "shfllock"]
NAME = {"native": "Native", "kd": "kd", "tclock": "TCLock", "shfllock": "ShflLock"}


def load(name):
    p = os.path.join(D, name)
    if not os.path.exists(p):
        return []
    out = []
    for l in open(p):
        l = l.strip()
        if l.startswith("{"):
            out.append(json.loads(l))
    return out


def fmt(x, nd=2):
    return "-" if x is None else ("%.*f" % (nd, x))


runs = load(T + ".jsonl")
bad = sum(not r["ok"] for r in runs)
rate = collections.defaultdict(dict)
deleg = {}
hb = collections.Counter()
for r in runs:
    rate[(r["family"], r["backend"])][r["workers"]] = r["mops"]
    if r["backend"] == "kd":
        k = r.get("kd_delta", {})
        deleg[(r["family"], r["workers"])] = 100.0 * k.get("delegated", 0) / max(r["ops"], 1)
        for c in ("handback", "hb_region", "done_in_region"):
            hb[c] += k.get(c, 0)
ws = sorted({r["workers"] for r in runs})
print("## Throughput (%s.jsonl): %d runs, %d not ok; kd %s\n" % (T, len(runs), bad, dict(hb)))
print("| lock | backend | " + " | ".join(str(w) for w in ws) + " |")
print("|---|---|" + "---|" * len(ws))
for f in FAM:
    for b in BE:
        v = rate.get((f, b))
        if not v:
            continue
        pk = max(v, key=v.get)
        print("| %s | %s | " % (f if b == "native" else "", NAME[b]) +
              " | ".join(("**%s**" % fmt(v[w]) if w == pk else fmt(v[w])) if w in v else "-" for w in ws) + " |")
    print("| | kd deleg %% | " + " | ".join("%.0f" % deleg[(f, w)] if (f, w) in deleg else "-" for w in ws) + " |")

print("\n## Ratios\n")
print("| lock | N | kd/Native | kd/TCLock | kd/ShflLock | Native/its peak |")
print("|---|---|---|---|---|---|")
for f in FAM:
    nat = rate[(f, "native")]
    for n in (16, 32, 64, 128):
        if n not in nat:
            continue
        k = rate[(f, "kd")].get(n)
        t = rate.get((f, "tclock"), {}).get(n)
        s = rate.get((f, "shfllock"), {}).get(n)
        q = lambda a, b: "%.2f" % (a / b) if a and b else "-"
        print("| %s | %d | %s | %s | %s | %s |" % (f, n, q(k, nat[n]), q(k, t), q(k, s), q(nat[n], max(nat.values()))))

lat = load(T + "-lat.jsonl")
L = {}
for r in lat:
    L[(r["family"], r["backend"], r["workers"])] = r.get("lat_ns", {})
lws = sorted({r["workers"] for r in lat})
print("\n## Latency (%s-lat.jsonl), us: p50 / p99 / p99.9\n" % T)
print("| lock | backend | " + " | ".join(str(w) for w in lws) + " |")
print("|---|---|" + "---|" * len(lws))
for f in FAM:
    for b in BE:
        cells = []
        for w in lws:
            x = L.get((f, b, w))
            cells.append("%.2f / %.2f / %.2f" % (x["p50"] / 1e3, x["p99"] / 1e3, x["p999"] / 1e3) if x and "p99" in x else "-")
        if any(c != "-" for c in cells):
            print("| %s | %s | " % (f if b == "native" else "", NAME[b]) + " | ".join(cells) + " |")

pm = load(T + "-pmu.txt")
print("\n## Cache lines per operation (%s-pmu.txt)\n" % T)
print("| lock | N | backend | Mops | ns/op | loads from another core, same socket | loads from the other socket | RFO misses | instructions | busy |")
print("|---|---|---|---|---|---|---|---|---|---|")
for r in pm:
    print("| %s | %d | %s | %.2f | %.0f | %.2f | %.2f | %.2f | %.0f | %.2f |" % (
        r["family"], r["workers"], NAME[r["backend"]], r["mops"], r["ns_per_op"], r["load_same_socket"],
        r["load_other_socket"], r["rfo_miss"], r["instructions"], r["busy"]))

ab = load(T + "-abl.jsonl")
A = collections.defaultdict(dict)
AD = {}
for r in ab:
    A[(r["family"], r["variant"])][r["workers"]] = r["mops"]
    AD[(r["family"], r["variant"], r["workers"])] = 100.0 * r.get("kd_delta", {}).get("delegated", 0) / max(r["ops"], 1)
aws = sorted({r["workers"] for r in ab})
VAR = ["plain", "noprefetch_nonuma", "nonuma", "noprefetch", "full", "nosticky", "always"]
print("\n## Ablation (%s-abl.jsonl), Mops (share delegated)\n" % T)
print("| lock | kd variant | " + " | ".join(str(w) for w in aws) + " |")
print("|---|---|" + "---|" * len(aws))
for f in FAM:
    for v in VAR:
        x = A.get((f, v))
        if not x:
            continue
        print("| %s | %s | " % (f if v == "plain" else "", v) +
              " | ".join("%.2f (%.0f)" % (x[w], AD[(f, v, w)]) if w in x else "-" for w in aws) + " |")
