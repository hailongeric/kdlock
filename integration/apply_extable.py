#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Let search_exception_tables() find the entries of kdlock's images.

An image may carry exception-table entries for copied instructions
(kernel/kd_image.c, kd_search_extables()). The kernel looks an address up in
its own table, the modules' and BPF's; this adds the images' last, under
CONFIG_KDLOCK. Without that option the call is an inline NULL.

    apply_extable.py <kernel-source-dir>

Safe to run again: an applied tree is left as it is.
"""
import sys

tree = sys.argv[1]
path = tree + "/kernel/extable.c"
src = open(path).read()
if "kd_search_extables" in src:
    sys.exit(0)
inc_anchor = "#include <linux/uaccess.h>\n"
call_anchor = "\tif (!e)\n\t\te = search_bpf_extables(addr);\n"
for anchor in (inc_anchor, call_anchor):
    if src.count(anchor) != 1:
        sys.exit("%s: anchor %r not found once" % (path, anchor))
src = src.replace(inc_anchor, inc_anchor + "#include <kdlock/kd_extable.h>\n")
src = src.replace(call_anchor, call_anchor +
                  "\t/* kdlock: entries of the translated copies (kd_image.c). */\n"
                  "\tif (!e)\n\t\te = kd_search_extables(addr);\n")
open(path, "w").write(src)
print("kd_search_extables hooked into", path)
