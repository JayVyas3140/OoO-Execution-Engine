#!/usr/bin/env python3
"""Classify differences between the project baseline (../../optimization_baseline/{rtl,tb}) and another copy of the original project
(a directory or a .zip), file by file. Never modifies anything. Usage:
    python3 scripts/compare_baseline.py <dir-or-zip> [--baseline <dir containing rtl/ and tb/>]
Levels: IDENTICAL(raw bytes) < LINE-ENDINGS only (CRLF/LF) < WHITESPACE only < COMMENTS only < FUNCTIONAL/OTHER."""
import sys, os, re, io, zipfile, hashlib
args = sys.argv[1:]
base = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "optimization_baseline"))
if "--baseline" in args:
    i = args.index("--baseline"); base = os.path.abspath(args[i + 1]); del args[i:i + 2]
src = args[0]
def load(path):
    files = {}
    if zipfile.is_zipfile(path):
        z = zipfile.ZipFile(path)
        for n in z.namelist():
            if n.endswith("/"): continue
            files[n.replace("\\", "/")] = z.read(n)
    else:
        for r, _, fs in os.walk(path):
            for f in fs:
                p = os.path.join(r, f); files[os.path.relpath(p, path).replace("\\", "/")] = open(p, "rb").read()
    return files
def find(files, rel):                       # tolerate an extra top-level folder in the zip
    for n in files:
        if n == rel or n.endswith("/" + rel): return files[n]
    return None
def lf(b): return b.replace(b"\r\n", b"\n")
def ws(b): return re.sub(rb"[ \t]+", b" ", re.sub(rb"[ \t]+\n", b"\n", lf(b))).strip()
def nocom(b):
    t = re.sub(rb"/\*.*?\*/", b"", lf(b), flags=re.S); t = re.sub(rb"//[^\n]*", b"", t)
    return re.sub(rb"\s+", b"", t)
other = load(src); res = []
for sub in ("rtl", "tb"):
    d = os.path.join(base, sub)
    for f in sorted(os.listdir(d)):
        if not f.endswith(".sv"): continue
        a = open(os.path.join(d, f), "rb").read(); b = find(other, f"{sub}/{f}")
        if b is None: res.append((f"{sub}/{f}", "MISSING in other")); continue
        if a == b: k = "IDENTICAL"
        elif lf(a) == lf(b): k = "line endings only"
        elif ws(a) == ws(b): k = "whitespace only"
        elif nocom(a) == nocom(b): k = "comments/format only (code tokens equal)"
        else: k = "FUNCTIONAL/OTHER difference"
        res.append((f"{sub}/{f}", k + f"  sha256(base)={hashlib.sha256(a).hexdigest()[:12]} other={hashlib.sha256(b).hexdigest()[:12]}"))
w = max(len(r[0]) for r in res)
for n, k in res: print(f"{n:<{w}}  {k}")
bad = [r for r in res if r[1].startswith(("FUNCTIONAL", "MISSING"))]
print("\nRESULT:", "functional or missing differences found" if bad else "no functional differences in rtl/ and tb/")
sys.exit(1 if bad else 0)
