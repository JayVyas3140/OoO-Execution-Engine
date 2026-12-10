#!/usr/bin/env python3
"""Build OoO_Final_v2.zip (+ MANIFEST.txt inside) from final_v2/. Excludes build products (*.vvp, *.smt2, build dirs),
older run/mutation directories (only the canonical run is kept) and files > 3 MB. Usage: package.py <out.zip>"""
import os, sys, zipfile, hashlib
F = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
out = os.path.abspath(sys.argv[1])
canon = open(os.path.join(F, "results", "canonical_run.txt")).read().strip().split("=")[1]
def keep(rel):
    p = rel.split("/")
    if p[0] == "results":
        if len(p) > 1 and p[1].startswith("mutation_") and len(p) > 2: return False
        if len(p) > 1 and p[1].startswith("run_") and p[1] != canon: return False
        if len(p) > 2 and p[1] == canon and p[2] == "build": return False
        if rel in ("results/formal_summary.tsv", "results/latest_run.txt", "results/latest_mutation.txt"): return False
    if rel.endswith((".vvp", ".smt2", ".pyc")) or "/__pycache__/" in rel: return False
    if p[0] == "formal" and len(p) > 1 and p[1] == "build" and os.path.getsize(os.path.join(F, rel)) > 3_000_000: return False
    if os.path.getsize(os.path.join(F, rel)) > 3_000_000: return False
    return True
files = []
for r, d, fs in os.walk(F):
    for f in fs:
        rel = os.path.relpath(os.path.join(r, f), F).replace(os.sep, "/")
        if rel != "MANIFEST.txt" and keep(rel): files.append(rel)
files.sort()
man = ["# MANIFEST of OoO_Final_v2.zip: size  sha256  path"]
for rel in files:
    b = open(os.path.join(F, rel), "rb").read(); man.append(f"{len(b):>9}  {hashlib.sha256(b).hexdigest()}  final_v2/{rel}")
open(os.path.join(F, "MANIFEST.txt"), "w").write("\n".join(man) + "\n")
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for rel in files + ["MANIFEST.txt"]: z.write(os.path.join(F, rel), "final_v2/" + rel)
print(len(files) + 1, "files ->", out, os.path.getsize(out), "bytes")
