#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""ctr_loop.py RUNTIME CT J SECONDS: one container launcher of macro2.sh's
ctr-* workloads, the way a container manager drives an OCI runtime: for
SECONDS, start and stop containers one after the other. Per container: an
overlay root (lower: the shared busybox rootfs CT/rootfs; upper and work of
its own), mounted with mount(2) as containerd's overlay snapshotter does,
an OCI bundle with CT/config.json (`runc spec` defaults: new pid, network,
ipc, uts, mount and cgroup namespaces, a cgroup of its own, /proc, /dev,
/sys mounted; the process runs /bin/true), `RUNTIME run` (the one exec),
then umount(2) and removal. Prints: started-and-exited, failed, seconds.
"""
import ctypes
import os
import shutil
import subprocess
import sys
import time

libc = ctypes.CDLL(None, use_errno=True)
rt, ct, j, secs = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
lower = os.path.join(ct, "rootfs").encode()
cfg = open(os.path.join(ct, "config.json"), "rb").read()
ok = bad = k = 0
t0 = time.monotonic()
while time.monotonic() - t0 < secs:
    cid = "c%s-%d" % (j, k)
    b, u = os.path.join(ct, "b", cid), os.path.join(ct, "u", cid)
    root = os.path.join(b, "rootfs")
    for d in (root, u + "/upper", u + "/work"):
        os.makedirs(d)
    opts = b"lowerdir=%s,upperdir=%s/upper,workdir=%s/work" % (lower, u.encode(), u.encode())
    if libc.mount(b"overlay", root.encode(), b"overlay", 0, opts) == 0:
        with open(os.path.join(b, "config.json"), "wb") as f:
            f.write(cfg)
        r = subprocess.run([rt, "run", "--bundle", b, cid], stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if r.returncode == 0:
            ok += 1
        else:
            bad += 1
            subprocess.run([rt, "delete", "-f", cid], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        libc.umount2(root.encode(), 0)
    else:
        bad += 1
    shutil.rmtree(b, ignore_errors=True)
    shutil.rmtree(u, ignore_errors=True)
    k += 1
print(ok, bad, "%.3f" % (time.monotonic() - t0))
