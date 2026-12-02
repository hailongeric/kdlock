#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Start the regular JIT daemon and time its successful image-load calls."""
import json
from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "jit"))
import kd_daemon
from kdjit.kernel import Device


def main():
    events_path = sys.argv.pop(1)
    load = Device.image_load
    with open(events_path, "x", buffering=1) as events:
        def observed(device, image_id, site, entry_off, text, gen, ex=(), flags=0):
            start = time.monotonic()
            load(device, image_id, site, entry_off, text, gen, ex, flags)
            events.write(json.dumps(dict(site=hex(site), begin=start, end=time.monotonic(),
                                         code_bytes=len(text))) + "\n")

        Device.image_load = observed
        kd_daemon.main()


if __name__ == "__main__":
    main()
