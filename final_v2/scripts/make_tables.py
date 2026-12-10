#!/usr/bin/env python3
"""Aggregate BENCH/COVERAGE lines of one run dir into markdown tables (stdout) and bench.csv."""
import sys, glob, os, csv
run = sys.argv[1]
rows, cov = [], []
for f in sorted(glob.glob(os.path.join(run, "logs", "*_integrated.log"))):
    tag = os.path.basename(f).replace("_integrated.log", "")
    for line in open(f, errors="replace"):
        if line.startswith("BENCH,"):
            p = line.strip().split(",")
            rows.append([tag] + p[2:])
        elif line.startswith("COVERAGE,"):
            cov.append([tag] + line.strip().split(",")[2:])
hdr = ["impl", "workload", "instr", "cycles", "stalls", "eu_busy_cyc", "rob_occ_sum", "rs_occ_sum", "max_ready_bypass"]
with open(os.path.join(run, "bench.csv"), "w", newline="") as fh:
    w = csv.writer(fh); w.writerow(hdr + ["IPC", "CPI", "EU_util", "ROB_avg", "RS_avg"])
    for r in rows:
        n, c = int(r[2]), int(r[3])
        w.writerow(r + [f"{n/c:.3f}", f"{c/n:.3f}", f"{int(r[5])/c:.3f}", f"{int(r[6])/c:.2f}", f"{int(r[7])/c:.2f}"])
order = ["base", "v1", "v2", "v2age0"]
impls = sorted({r[0] for r in rows}, key=lambda x: order.index(x) if x in order else 9)
works = []
for r in rows:
    if r[1] not in works: works.append(r[1])
by = {(r[0], r[1]): r for r in rows}
print("| workload | instr | " + " | ".join(f"{i}: cycles / IPC / stalls" for i in impls) + " |")
print("|---|---|" + "---|" * len(impls))
for w in works:
    cells = []
    for i in impls:
        r = by.get((i, w))
        cells.append(f"{r[3]} / {int(r[2])/int(r[3]):.3f} / {r[4]}" if r else "-")
    n = next((by[(i, w)][2] for i in impls if (i, w) in by), "")
    print(f"| {w} | {n} | " + " | ".join(cells) + " |")
print()
print("| workload | " + " | ".join(f"{i}: EU util / ROB avg / RS avg / max ready-bypass" for i in impls) + " |")
print("|---|" + "---|" * len(impls))
for w in works:
    cells = []
    for i in impls:
        r = by.get((i, w))
        cells.append(f"{int(r[5])/int(r[3]):.2f} / {int(r[6])/int(r[3]):.2f} / {int(r[7])/int(r[3]):.2f} / {r[8]}" if r else "-")
    print(f"| {w} | " + " | ".join(cells) + " |")
print()
for c in cov: print("COVERAGE", c)
