#!/usr/bin/env python3
"""Build an installable OpenWrt .ipk from the files/ tree — no SDK, no toolchain.

ipk = gzip-compressed tar (OpenWrt >= 22.03 / opkg 0.4 format) containing:
    ./debian-binary      "2.0\n"
    ./control.tar.gz     ./control ./conffiles ./postinst ./prerm
    ./data.tar.gz        ./etc/... ./usr/...

Usage:
    python3 tools/mkipk.py                  # version 1.0.0-1
    python3 tools/mkipk.py 1.2.3-1           # explicit version
    VERSION=1.2.3-1 python3 tools/mkipk.py   # from env (e.g. git tag)
"""

import io
import os
import re
import sys
import tarfile
import gzip
import time

NAME = "usbwan"
DEFAULT_VERSION = "1.1.0-1"
ARCH = "all"
MAINTAINER = "zsz520 <zsz520@users.noreply.github.com>"
DEPENDS = "luci-base, odhcpd-ipv6only"
SECTION = "net"
DESCRIPTION_SHORT = "USB tethering: WAN + IPv6 relay + USB-first routing"
DESCRIPTION_LONG = (
    "Creates and maintains the USB-tethered WAN (network.wwan + firewall zone), "
    "hands the IPv6 prefix announced by the phone over RA down to LAN clients via "
    "odhcpd relay, and implements USB-first / wired-fallback route priority. "
    "Drop-in replacement for the USB tethering part of luci-app-modemdata."
)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES = os.path.join(ROOT, "files")
OUTDIR = os.path.join(ROOT, "dist")

# 保留固定 mtime，产出可复现
EPOCH = 1765000000

POSTINST = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] || {
	/etc/init.d/usbwan enable
	/etc/init.d/usbwan apply >/dev/null 2>&1
}
exit 0
"""

PRERM = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] || /etc/init.d/usbwan stop >/dev/null 2>&1
exit 0
"""

CONFFILES = "/etc/config/usbwan\n"


def _norm(info):
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.mtime = EPOCH
    info.mode = info.mode & 0o755 if info.isdir() else (info.mode & 0o111 and 0o755 or 0o644)
    return info


def _tar_gz(members):
    """members: list of (arcname, bytes, mode). Returns gzip-compressed tar bytes."""
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.GNU_FORMAT) as tf:
        root = tarfile.TarInfo(".")
        root.type = tarfile.DIRTYPE
        root.mode = 0o755
        root.uid = root.gid = 0
        root.uname = root.gname = "root"
        root.mtime = EPOCH
        tf.addfile(root)
        for arcname, data, mode in members:
            ti = tarfile.TarInfo(arcname)
            ti.size = len(data)
            ti.mode = mode
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = "root"
            ti.mtime = EPOCH
            tf.addfile(ti, io.BytesIO(data))
    out = io.BytesIO()
    with gzip.GzipFile(fileobj=out, mode="wb", mtime=EPOCH, compresslevel=9) as gz:
        gz.write(raw.getvalue())
    return out.getvalue()


# 需要可执行位的路径（Windows 上 os.access(X_OK) 不可靠）
EXEC_RE = re.compile(r"^(etc/(init\.d|hotplug\.d|uci-defaults)/|tools/.*\.sh$)")


def file_mode(rel):
    return 0o755 if EXEC_RE.match(rel) else 0o644


def build_data():
    members = []
    total = 0
    for dirpath, dirnames, filenames in os.walk(FILES):
        dirnames.sort()
        for fn in sorted(filenames):
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, FILES).replace(os.sep, "/")
            with open(full, "rb") as f:
                data = f.read()
            total += len(data)
            members.append(("./" + rel, data, file_mode(rel)))
    return _tar_gz(members), max(1, (total + 1023) // 1024)


def _wrap(text, width=78):
    words, lines, cur = text.split(), [], ""
    for w in words:
        if cur and len(cur) + 1 + len(w) > width:
            lines.append(cur)
            cur = w
        else:
            cur = (cur + " " + w).strip()
    if cur:
        lines.append(cur)
    return lines


def build_control(version, installed_kb):
    desc = " " + "\n ".join([DESCRIPTION_SHORT + "."] + _wrap(DESCRIPTION_LONG))
    control = (
        "Package: %s\n"
        "Version: %s\n"
        "Depends: %s\n"
        "Architecture: %s\n"
        "Section: %s\n"
        "Priority: optional\n"
        "Maintainer: %s\n"
        "Installed-Size: %d\n"
        "Description:%s\n"
    ) % (NAME, version, DEPENDS, ARCH, SECTION, MAINTAINER, installed_kb, desc)
    members = [
        ("./control", control.encode(), 0o644),
        ("./conffiles", CONFFILES.encode(), 0o644),
        ("./postinst", POSTINST.encode(), 0o755),
        ("./prerm", PRERM.encode(), 0o755),
    ]
    return _tar_gz(members)


def main():
    version = (sys.argv[1] if len(sys.argv) > 1 else os.environ.get("VERSION") or DEFAULT_VERSION).lstrip("v")
    os.makedirs(OUTDIR, exist_ok=True)
    data, kb = build_data()
    ctrl = build_control(version, kb)
    ipk = _tar_gz([
        ("./debian-binary", b"2.0\n", 0o644),
        ("./control.tar.gz", ctrl, 0o644),
        ("./data.tar.gz", data, 0o644),
    ])
    out = os.path.join(OUTDIR, "%s_%s_%s.ipk" % (NAME, version, ARCH))
    with open(out, "wb") as f:
        f.write(ipk)
    print("built %s (%d bytes)" % (out, len(ipk)))


if __name__ == "__main__":
    main()
