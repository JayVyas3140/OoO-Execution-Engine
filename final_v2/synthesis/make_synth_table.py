#!/usr/bin/env python3
"""Parse synthesis/out/*.stat|*.sta.txt|*.log into markdown + csv tables (no numbers are invented)."""
import re, glob, os, csv, sys
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out")
impls = ["base", "v1", "v2", "v2age0"]; tags = ["full", "cone_ready", "cone_commit"]
def stat_cells(path):
    c = {}; total = None
    if not os.path.exists(path): return c, total
    for l in open(path, errors="replace"):
        m = re.match(r"\s+Number of cells:\s+(\d+)", l)
        if m and total is None: total = int(m.group(1)); continue
        m = re.match(r"\s+(\S+)\s+(\d+)\s*(?:[\d.]+)?\s*$", l)
        if m and total is not None and (m.group(1).startswith("$") or m.group(1).startswith("sky130")): c[m.group(1)] = int(m.group(2))
    return c, total
def area(path):
    for l in open(path, errors="replace") if os.path.exists(path) else []:
        m = re.search(r"Chip area for module .*?:\s+([\d.]+)", l)
        if m: return float(m.group(1))
    return None
def delay(path):
    d = None; sp = ep = ""
    for l in open(path, errors="replace") if os.path.exists(path) else []:
        m = re.search(r"Delay =\s*([\d.]+) ps", l)
        if m: d = float(m.group(1))
        m = re.search(r"Start-point = (.*)\.  End-point = (.*)\.", l)
        if m: sp, ep = m.group(1), m.group(2)
    return d, sp, ep
rows = []
for i in impls:
    for t in tags:
        pre = os.path.join(D, f"{i}_{t}")
        g, gt = stat_cells(pre + ".generic.stat")
        ff = sum(v for k, v in g.items() if "DFF" in k or "DLATCH" in k)
        mux = g.get("$_MUX_", 0)
        gates = (gt or 0) - ff - mux if gt else None
        tc, tt = stat_cells(pre + ".tech.stat")
        seq = sum(v for k, v in tc.items() if "__df" in k or "__dl" in k or "__sdf" in k or "__edf" in k)
        mx = sum(v for k, v in tc.items() if "__mux" in k)
        a = area(pre + ".tech.stat")
        lc, lt = stat_cells(pre + ".lut4.stat")
        lut = sum(v for k, v in lc.items() if k.startswith("$lut"))
        dl, sp, ep = delay(pre + ".sta.txt") if os.path.exists(pre + ".sta.txt") and open(pre + ".sta.txt").read().strip() else (None, "", "")
        if dl is None:  # fall back to log
            dl, sp, ep = delay(pre + ".log")
        rows.append(dict(impl=i, scope=t, generic_cells=gt, generic_ff=ff, generic_mux=mux, generic_other_gates=gates,
                         tech_cells=tt, tech_seq=seq, tech_comb=(tt - seq) if tt else None, tech_mux_cells=mx,
                         area_um2=a, lut4=lut, abc_delay_ps=dl, start=sp, end=ep))
with open(os.path.join(D, "..", "synth_summary.csv"), "w", newline="") as fh:
    w = csv.DictWriter(fh, fieldnames=list(rows[0].keys())); w.writeheader(); w.writerows(rows)
def f(x, fmt="{}"): return "-" if x is None else fmt.format(x)
print("| design | scope | generic cells | FF | $_MUX_ | other gates | LUT4 | sky130 cells | seq cells | comb cells | mux2/4 cells | area um2 (cells only, no wires) | ABC delay ps |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for r in rows:
    print(f"| {r['impl']} | {r['scope']} | {f(r['generic_cells'])} | {r['generic_ff']} | {r['generic_mux']} | {f(r['generic_other_gates'])} | {r['lut4']} | {f(r['tech_cells'])} | {r['tech_seq']} | {f(r['tech_comb'])} | {r['tech_mux_cells']} | {f(r['area_um2'], '{:.0f}')} | {f(r['abc_delay_ps'], '{:.0f}')} |")
