#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""kd_drop_sites.py FILE...: unpublish every site named in daemon logs
("site 0x...: N instructions") or state files (kd_daemon.py --state).

A daemon that exits turns delegation off but leaves its images published;
the next daemon turns delegation on again, and every site it does not
publish itself still runs the old image, and never asks for a new one (the
kernel requests only sites without an image). An A/B of two translator
configurations in one boot therefore starts each daemon from a kernel
without images: run this, with no daemon running, before each. Guest
only (/dev/kdlock)."""
import errno, json, os, re, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../jit"))
from kdjit.kernel import Device  # noqa: E402

sites = set()
for path in sys.argv[1:]:
    try:
        text = open(path, errors="replace").read()
    except OSError:
        continue
    if path.endswith(".json"):
        try:
            sites |= {int(s) for s in json.loads(text).get("sites", {})}
        except ValueError:
            pass
        continue
    sites |= {int(m, 16) for m in re.findall(r"^site (0x[0-9a-f]+): \d+ instructions", text, re.M)}
dev = Device()
dropped = 0
for s in sorted(sites):
    try:
        dev.site_drop(s)
        dropped += 1
    except OSError as err:
        if err.errno != errno.ENOENT:
            raise
print("dropped %d of %d sites" % (dropped, len(sites)))
