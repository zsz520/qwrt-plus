#!/usr/bin/env python3
"""Sanity-check a built .ipk: gzip-tar wrapper + debian-binary + control/data presence."""
import glob
import gzip
import io
import sys
import tarfile

files = sys.argv[1:] or glob.glob("dist/*.ipk")
if not files:
    sys.exit("no ipk found")

for f in files:
    raw = open(f, "rb").read()
    if raw[:2] != b"\x1f\x8b":
        sys.exit("%s: not a gzip-compressed ipk (OpenWrt >= 22.03 format)" % f)
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(raw)), mode="r:") as tf:
        names = tf.getnames()
        need = {"./debian-binary", "./control.tar.gz", "./data.tar.gz"}
        missing = need - set(names)
        if missing:
            sys.exit("%s: missing %s (got %s)" % (f, missing, names))
        ctrl = tf.extractfile("./control.tar.gz").read()
        with tarfile.open(fileobj=io.BytesIO(gzip.decompress(ctrl)), mode="r:") as ct:
            cnames = ct.getnames()
        if "./control" not in cnames:
            sys.exit("%s: control.tar.gz has no ./control (%s)" % (f, cnames))
        data = tf.extractfile("./data.tar.gz").read()
        with tarfile.open(fileobj=io.BytesIO(gzip.decompress(data)), mode="r:") as dt:
            dnames = [n for n in dt.getnames() if n.startswith("./etc") or n.startswith("./usr")]
    print("OK %s | members=%s | files=%d" % (f, names, len(dnames)))
