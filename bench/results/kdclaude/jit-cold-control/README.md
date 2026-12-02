# Cold translation at one Linux lock acquisition site

This is a prospective control for the translator with revision `b624c2bd`'s per-CPU region policy. No cold trial using this protocol has been measured. The primary 107-case sweep starts the daemon from learned state and adds two training passes per workload. Its throughput and counters cannot recover the time an empty translator takes to serve its first request. [Primary sweep](../micro-select-20261201-64cpu/README.md)

## Cases and measurement

One trial exercises a single acquisition site in an otherwise idle guest. The short-site candidate uses the file-table lock when 64 threads toggle the close-on-exec flag on their own descriptors and verify every readback. It targets `set_close_on_exec`. The large-site candidate is will-it-scale's `mmap1`, which maps and unmaps untouched 128 MiB anonymous regions. Only `vm_mmap_pgoff` is admitted. Unmapping still contributes to the workload's rate. Compare the observed image sizes before characterizing either arm as small or large.

Each arm uses the same will-it-scale driver, thread count, placement and one-second workload samples. A new guest boot per trial ensures no images from a previous daemon can execute. Use the same guest kernel and translator, host frequency, affinity and idle-host conditions for every replicate. Start the first daemon of each boot with empty learned state. Allow only the target function and check the actual number of distinct published site addresses in the output. Alternate the order of the two arms over at least three pairs of boots and report each replicate. Begin time is workload process launch, which includes thread startup. The observations are elapsed wall times.

| Measure | Operational definition |
| --- | --- |
| First publication | The monotonic timestamps bracketing the first successful target image-load ioctl. Publication takes place inside this interval. The observer also records linked machine-code bytes and address for every successful load. These bytes exclude page rounding and exception metadata. |
| First full delegation | The interval between the last zero and first positive sample of the cumulative `delegated` count. Attribution requires a fresh exclusive boot, one published site and zero nested-delegation events, as the counter otherwise includes completions for other work. The interval denotes activity at the site across the guest. |
| Sustained throughput | Discard the startup interval, combine successive five samples into nonoverlapping blocks, and normalize counts by elapsed time. Take the median of the last six full block rates. Report the beginning of the final consecutive run of at least six blocks within 5% of this median. This measures the workload's rate independently of whether any section completed in translated code. |
| Censored observations | Record the observation horizon and retain a missing value if no publication, attributable completion or terminal plateau is observed. A trial with multiple sites has no single-site completion result. |

## Guest procedure

Follow the project's existing idle-guest and recovery-snapshot procedure before starting a live daemon. Prepare binaries once in the guest so compilation never warms a measurement boot. This driver accepts `-n 32` for 32 cores per socket.

```sh
cd /root/host_fs/kdlock
D=bench/results/kdclaude/jit-cold-control
mkdir -p /root/cold-bins
cc -O2 -DTHREADS bench/wis/main.c "$D/setfd.c" -pthread -o /root/cold-bins/setfd_threads
cc -O2 -DTHREADS bench/wis/main.c bench/wis/tests/mmap1.c -pthread -o /root/cold-bins/mmap1_threads
```

On a clean instrumented boot, run only one arm. Use a fresh directory for each replicate. Record the VM topology, host CPU frequency, kernel configuration and the pre/post `pcpu.py obj_stock memcg_stock` checks alongside the trial. Repeat the command with `mmap1` and its executable on another clean boot.

```sh
cd /root/host_fs/kdlock
D=bench/results/kdclaude/jit-cold-control
python3 "$D/trial.py" setfd /root/cold-bins/setfd_threads /root/cold-setfd-01
```

The collector owns its daemon and shuts it down after the workload. It keeps the allow list, binary and translator hashes, boot ID, basis for every measured interval, raw workload and publication records, and counters. Check kernel messages and the region counters for each replicate. A missing image or zero delegated completions at the mapping site under conservative translation is an informative outcome. `summary.json` reports successful publication counts, which exclude unsuccessful translation attempts. `publications.jsonl` retains any late successful build terminating outside the measurement window.

## Archived observations

The earlier `fx1` series used kdall44 with the preceding per-CPU policy. In its changed-daemon arm the log records **27 successful publications** for `vm_mmap_pgoff+0xe7`. Its first published image contained **52,802 decoded instructions and 327,306 code bytes**. The last contained **59,447 instructions and 366,064 code bytes**. These are individual-image sizes. In the same workload the mapping sites began completing after approximately 3–4 minutes of contended load. The archived publication lines have no per-publication clock readings and the completion counts span multiple sites. [Site identity](../metis-20261201-64cpu/data/m2/sites.txt) · [Publication log](../metis-20261201-64cpu/data/fx1/kdd-after.log) · [Workload timing](../metis-20261201-64cpu/README.md)
