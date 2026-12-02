# Futex user-access guard across address spaces

This paired correctness workload drives one process-shared futex through the same Linux API with threads or with processes. Both arms map page zero of one memfd at one alias per worker and pass their own alias to the kernel. Threads can access all aliases. Each process has one worker, maps only its own alias, and leaves the other workers' aliases inaccessible. The backing word and futex key are shared in both arms. Participants inherit the same default protection-key settings.

Every worker calls `FUTEX_WAIT` with an expected value the mutex word can never hold and checks for `EAGAIN`. Workers also acquire a three-state mutex on that word, increment a counter, and release the mutex with `FUTEX_WAKE` when there may be sleepers. All workers must terminate within the watchdog interval, the mutex must end free, both the protected counter and the number of verified mismatches must equal workers times iterations, and at least one blocking wait must return and one wake must find a recipient. The workload uses the shared form of both futex operations in both arms. It pins one worker to each of the first available CPUs. Each arm runs a fixed number of operations. This is a correctness experiment.

## Running in the project VM

Use an idle `kdclaude` guest with the project recovery snapshot and the instrumented Linux 7.0 kernel. In one boot, run the plain pair, then start the project's unbuffered verbose JIT daemon with a fresh state and an allow file containing only `futex_q_lock`. Use an initial state with no unrelated published images. Warm the same-site translation with the threads arm and retain the daemon log. Confirm from the log and running kernel symbols that the installed image for the wait path includes the guarded user read. Record the exact acquisition-site address, the guarded native instruction, kernel and translator revisions, and the daemon arguments. In the absence of a published target image, a successful userspace run checks only the local path. The runner leaves the daemon and its configuration under the operator's control.

From this directory in the guest:

```sh
./run.sh /tmp/futex-plain plain 60 20000
# Once the futex-only daemon is ready, link the same workload for its warm-up.
cc -std=gnu11 -O2 -Wall -Wextra -Werror -pthread futex_control.c -o /tmp/futex-control-warm
/tmp/futex-control-warm threads 60 20000
DAEMON_LOG=/path/to/active-kdd.log ./run.sh /tmp/futex-guarded guarded 60 20000
```

Each output directory must be new. Runs follow threads, processes, processes, threads. Inspect the per-arm correctness reports, deltas, lock-byte checks, and daemon event excerpts along with the complete daemon log. Treat a timeout, an unexpected futex return, or a failed check as a failed workload.

## Attributing a rejection

A process-arm rejection requires a verbose handback event at the identified acquisition site and the guarded futex instruction, with the low 16 exit-code bits equal to `0x0206` (`KD_X_FRONTIER` plus `KD_X_OP_USER`). The kernel may set higher region flags. Use the image publication records to check for replacement or suspension during the run. Daemon reports are bounded per image, the event ring can drop events, and polling may shift a report across a workload boundary. If attribution is ambiguous, run each arm with its own fresh publication and daemon log after the same warm-up. A missing event, a published image, or a positive system-wide `hb_user` delta alone cannot establish a site-specific outcome.

For the same-address-space arm, pair positive completed delegations with a confirmed guarded target image, an isolated enabled site, and the absence of user-access handbacks. The global counters include other background users of that site. The kernel does not count individual successful executions of the guard by waiter or by instruction. Report the available observations and label any stronger claims about individual checks as unmeasured. Both arms use ordinary protection-key settings; a protection-key mismatch requires a separate experiment.

## Status

No guest measurements are archived for this control. The source host passed a C syntax-only check with warnings-as-errors and a Bash syntax check. Its read-only SSH preflight to the project VM was blocked by the session's socket permissions. The binary and runner have yet to be exercised in the guest.
