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

NAME = "qwrt-plus"
DEFAULT_VERSION = "1.0.0-1"
ARCH = "all"
MAINTAINER = "zsz520 <zsz520@users.noreply.github.com>"
DEPENDS = "luci-base, odhcpd-ipv6only"
SECTION = "net"
DESCRIPTION_SHORT = "QWRT Plus: USB tethering, WiFi quick setup, one-click AP, LED"
DESCRIPTION_LONG = (
    "USB tethering: creates network.wwan + firewall zone, relays the phone's IPv6 "
    "/64 to LAN clients via odhcpd relay, prefers USB over the wired WAN. "
    "WiFi quick setup: change SSID/password of several SSIDs at once with a merge "
    "switch for 2.4G/5G unification. One-click AP: bridge the uplink into LAN, take "
    "the management address from the upstream router and disable local DHCP/NAT."
)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES = os.path.join(ROOT, "files")
OUTDIR = os.path.join(ROOT, "dist")

# 保留固定 mtime，产出可复现
EPOCH = 1765000000

POSTINST = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] || {
	# 升级安装后必须能自愈：清掉上一版 prerm 可能留下的 stopped 标记与残留锁
	rm -f /var/run/qwrt-usb.stopped
	rm -rf /var/run/qwrt-usb.lock
	[ -x /etc/init.d/qwrt-usb ] && /etc/init.d/qwrt-usb enable
	# AP 模式下不要拉起 USB 共享（会重建 wwan 并和桥接冲突）
	[ -f /etc/qwrt-plus/ap.active ] || { [ -x /etc/init.d/qwrt-usb ] && /etc/init.d/qwrt-usb apply >/dev/null 2>&1; }
	[ -x /etc/init.d/qwrt-wd ] && /etc/init.d/qwrt-wd enable
	[ -x /etc/init.d/qwrt-wd ] && /etc/init.d/qwrt-wd restart
	[ -x /etc/init.d/qwrt-led ] && /etc/init.d/qwrt-led enable
	[ -x /etc/init.d/qwrt-led ] && /etc/init.d/qwrt-led restart
	# AP 模式下把保底地址看门狗拉起来（路由模式下它只是空转）
	if [ -f /etc/qwrt-plus/ap.active ] && [ -x /etc/init.d/qwrt-ap-wd ]; then
		/etc/init.d/qwrt-ap-wd enable  >/dev/null 2>&1
		/etc/init.d/qwrt-ap-wd restart >/dev/null 2>&1
	fi
	# IPv6 中继开着就重新落一次配置（升级后 odhcpd 配置可能被冲掉）
	if [ "$(uci -q get qwrt-plus.v6.enabled)" = "1" ] && [ -x /etc/init.d/qwrt-v6relay ]; then
		/etc/init.d/qwrt-v6relay apply >/dev/null 2>&1
	fi
}
exit 0
"""

PRERM = """#!/bin/sh
# 升级场景不要 stop（会打 stopped 标记并删掉 wwan，postinst 又会被锁挡住）
# 只把接口放下，配置保留，postinst 的 apply 会重新拉起
[ -n "${IPKG_INSTROOT}" ] || {
	ifdown wwan  >/dev/null 2>&1
	ifdown wwan6 >/dev/null 2>&1
}
exit 0
"""

CONFFILES = "/etc/config/qwrt-plus\n"


def _norm(info):
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.mtime = EPOCH
    info.mode = info.mode & 0o755 if info.isdir() else (info.mode & 0o111 and 0o755 or 0o644)
    return info


def _tar_gz(members, dirs=None):
    """members: list of (arcname, bytes, mode). dirs: list of dir paths without leading ./"""
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.GNU_FORMAT) as tf:
        root = tarfile.TarInfo(".")
        root.type = tarfile.DIRTYPE
        root.mode = 0o755
        root.uid = root.gid = 0
        root.uname = root.gname = "root"
        root.mtime = EPOCH
        tf.addfile(root)
        for d in (dirs or []):
            di = tarfile.TarInfo("./" + d)
            di.type = tarfile.DIRTYPE
            di.mode = 0o755
            di.uid = di.gid = 0
            di.uname = di.gname = "root"
            di.mtime = EPOCH
            tf.addfile(di)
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
EXEC_RE = re.compile(r"^(etc/(init\.d|hotplug\.d|uci-defaults)/|usr/bin/|tools/.*\.sh$)")


def file_mode(rel):
    return 0o755 if EXEC_RE.match(rel) else 0o644


def build_data():
    members = []
    total = 0
    dirs = []
    for dirpath, dirnames, filenames in os.walk(FILES):
        dirnames.sort()
        rel_dir = os.path.relpath(dirpath, FILES).replace(os.sep, "/")
        if rel_dir != ".":
            dirs.append(rel_dir)
        for fn in sorted(filenames):
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, FILES).replace(os.sep, "/")
            with open(full, "rb") as f:
                data = f.read()
            total += len(data)
            members.append(("./" + rel, data, file_mode(rel)))
    return _tar_gz(members, sorted(dirs)), max(1, (total + 1023) // 1024)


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
