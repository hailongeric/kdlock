#!/usr/bin/env python3
# ps_corpus.py K DIR LIST: a K-times larger Psearchy corpus with the same number of files
# (pedsort accepts fewer than 100000, NFILES): file i of DIR is the concatenation of source
# files i, i+S, i+2S, ... (K of them, S = N/K, modulo N) of /root/appbench/text-files.txt,
# so every file carries K different source files' words. LIST gets the new file list in the
# order of the original (largest first, as TCLock's prefetch sorted it).
import os, sys
K, D, L = int(sys.argv[1]), sys.argv[2], sys.argv[3]
src = [l.rstrip("\n") for l in open("/root/appbench/text-files.txt")]
N = len(src); S = max(1, N // K)
os.makedirs(D, exist_ok=True)
with open(L, "w") as lst:
    for i in range(N):
        out = os.path.join(D, "f%06d.txt" % i)
        with open(out, "wb") as o:
            for k in range(K):
                with open(src[(i + k * S) % N], "rb") as f:
                    o.write(f.read())
        lst.write(out + "\n")
