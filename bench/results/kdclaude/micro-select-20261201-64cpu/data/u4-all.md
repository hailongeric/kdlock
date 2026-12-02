## Pool (u1, native at 16 and 64 workers)

| suite | points | with a value at 64 | lock time share >= 20% | >= 50% | >= 80% |
|---|---|---|---|---|---|
| real API (api_stress) | 5 | 5 | 5 | 5 | 5 |
| will-it-scale, threads | 59 | 58 | 28 | 28 | 25 |
| will-it-scale, processes | 60 | 58 | 19 | 14 | 12 |
| stress-ng | 234 | 225 | 109 | 83 | 57 |
| vm-scalability | 20 | 19 | 12 | 6 | 2 |
| perf bench epoll | 2 | 2 | 2 | 2 | 2 |
| perf bench futex | 6 | 6 | 0 | 0 | 0 |
| perf bench sched | 1 | 1 | 0 | 0 | 0 |
| hackbench | 4 | 4 | 1 | 0 | 0 |
| UnixBench | 7 | 7 | 3 | 2 | 1 |
| ebizzy | 1 | 1 | 0 | 0 | 0 |
| tlbflush | 1 | 1 | 0 | 0 | 0 |
| all | 400 | 387 | 179 | 140 | 104 |

## Candidates: lock time share >= 0% at 64 workers (400), by lock time share

| candidate | suite | lock time share | spinning | asleep | u1 CPU lock share | u1 of busy time | lock | busy | native 16 | native 64 | 64/16 | off/native | on/native | on/off | delegated | handbacks | hb_region | done_in_region | top symbols |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| wis-brk1 | will-it-scale, threads | 100% | 84% | 33% | 87% | 96% | mutex/rwsem | 91% | 7.146e+05 | 3.771e+05 | 0.53 | 1.98 | 1.96 | 0.99 | 820 | 610 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| wis-brk2 | will-it-scale, threads | 100% | 85% | 29% | 90% | 96% | mutex/rwsem | 93% | 7.037e+05 | 2.597e+05 | 0.37 | 2.91 | 1.49 | 0.51 | 208 | 677 | 0 | 0 | osq_lock 81%, __raw_callee_save___kvm_vcpu_is_preempted 13%, rwsem_spin_on_owner 1% |
| wis-mmap1 | will-it-scale, threads | 100% | 80% | 38% | 85% | 96% | mutex/rwsem | 89% | 2.949e+05 | 1.219e+05 | 0.41 | 2.04 | 1.98 | 0.97 | 0 | 2671 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 2% |
| wis-mmap2 | will-it-scale, threads | 100% | 81% | 31% | 88% | 96% | mutex/rwsem | 91% | 3.463e+05 | 1.812e+05 | 0.52 | 2.01 | 1.96 | 0.98 | 0 | 1620 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, rwsem_spin_on_owner 1% |
| wis-unlink1 | will-it-scale, threads | 100% | 89% | 16% | 91% | 96% | mutex/rwsem | 95% | 2.602e+05 | 1.742e+05 | 0.67 | 1.67 | 0.99 | 0.59 | 540047 | 30322 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, rwsem_spin_on_owner 1% |
| wisp-unlink1 | will-it-scale, processes | 100% | 88% | 17% | 91% | 96% | mutex/rwsem | 95% | 2.581e+05 | 1.758e+05 | 0.68 | 1.67 | 1.01 | 0.61 | 904534 | 2436 | 426 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| sng-filerace | stress-ng | 100% | 69% | 253% | 42% | 43% | spinlock | 98% | 6829 | 1.571e+04 | 2.30 | 1.14 | 1.09 | 0.95 | 8458145 | 12 | 0 | 0 | native_queued_spin_lock_slowpath 35%, atime_needs_update 6%, find_positive_dentry 6% |
| sng-clone | stress-ng | 100% | 17% | 380% | 6% | 33% | spinlock | 19% | 1514 | 888.3 | 0.59 | 1.71 | 1.39 | 0.81 | 7466 | 0 | 0 | 0 | _raw_spin_lock_irqsave 17%, copy_page_range 11%, mutex_spin_on_owner 7% |
| sng-shm-sysv | stress-ng | 100% | 49% | 76% | 49% | 59% | mutex/rwsem | 85% | 1.43e+04 | 1.156e+04 | 0.81 | 0.94 | 0.94 | 1.00 | 5048 | 1310 | 416 | 0 | osq_lock 43%, __raw_callee_save___kvm_vcpu_is_preempted 6%, native_queued_spin_lock_slowpath 4% |
| sng-pipeherd | stress-ng | 100% | 24% | 114% | 0% | 5% | spinlock | 0% | 6.168e+06 | 4.74e+07 | 7.68 | - | - | - | - | - | - | - | 0x0000000000168640 7%, asm_sysvec_apic_timer_interrupt 7%, _raw_spin_lock 5% |
| sng-mmapfork | stress-ng | 100% | 6% | 165% | 0% | 63% | spinlock | 0% | 33.01 | 125.7 | 3.81 | 1.01 | 1.12 | 1.11 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 63%, __free_one_page 4%, hook_cred_free 2% |
| sng-madvise | stress-ng | 100% | 4% | 527% | 1% | 1% | - | 96% | 21.3 | 56.04 | 2.63 | - | - | - | - | - | - | - | memcpy 8%, mangle_path 8%, strchr 6% |
| sng-vma | stress-ng | 100% | 10% | 101% | 0% | 8% | spinlock | 0% | 3.095e+04 | 6.506e+04 | 2.10 | - | - | - | - | - | - | - | lapic_next_deadline 5%, update_sd_lb_stats.constprop.0 4%, 0x00000000001ec212 4% |
| sng-flock | stress-ng | 100% | 67% | 57% | 66% | 71% | spinlock | 93% | 1.153e+06 | 1.031e+06 | 0.89 | 1.05 | 1.01 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 68%, __percpu_down_read 2%, flock_lock_inode 2% |
| ub-shell8 | UnixBench | 100% | 9% | 1343% | 12% | 16% | spinlock | 76% | 6312 | 6004 | 0.95 | - | - | - | - | - | - | - | native_queued_spin_lock_slowpath 7%, _raw_spin_lock 4%, 0x00000000001d4d64 4% |
| sng-cpu-sched | stress-ng | 100% | 64% | 149% | 0% | 7% | spinlock | 1% | 1133 | 4150 | 3.66 | - | - | - | - | - | - | - | folios_put_refs 7%, unmap_page_range 6%, smp_call_function_many_cond 6% |
| sng-landlock | stress-ng | 100% | 71% | 58% | 46% | 63% | spinlock | 73% | 959 | 603 | 0.63 | 1.83 | 1.87 | 1.02 | 146815 | 4554 | 27 | 0 | native_queued_spin_lock_slowpath 61%, lockref_get_not_dead 2%, path_init 2% |
| sng-seccomp | stress-ng | 100% | 50% | 123% | 46% | 51% | mutex/rwsem | 90% | 5160 | 8486 | 1.64 | 1.25 | 1.18 | 0.95 | 1598 | 0 | 0 | 0 | osq_lock 41%, do_jit 13%, __raw_callee_save___kvm_vcpu_is_preempted 7% |
| sng-set | stress-ng | 100% | 13% | 89% | 6% | 8% | spinlock | 76% | 1.306e+05 | 1.355e+05 | 1.04 | - | - | - | - | - | - | - | refcount_dec_and_lock_irqsave 34%, prepare_creds 7%, put_ucounts 6% |
| sng-unshare | stress-ng | 100% | 38% | 20448% | 0% | 5% | spinlock | 1% | 169.1 | 192.5 | 1.14 | - | - | - | - | - | - | - | rcu_cblist_dequeue 6%, _raw_spin_lock 4%, put_ucounts 2% |
| sng-chattr | stress-ng | 100% | 73% | 67% | 68% | 77% | mutex/rwsem | 88% | 7141 | 6189 | 0.87 | 2.14 | 1.79 | 0.84 | 2679257 | 1 | 0 | 0 | osq_lock 40%, native_queued_spin_lock_slowpath 26%, __raw_callee_save___kvm_vcpu_is_preempted 6% |
| sng-ramfs | stress-ng | 100% | 33% | 94% | 33% | 49% | spinlock | 67% | 2.101e+04 | 1.686e+04 | 0.80 | 1.14 | 1.12 | 0.98 | 30085 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 32%, rwsem_spin_on_owner 5%, osq_lock 5% |
| sng-epollmany | stress-ng | 99% | 93% | 7% | 93% | 98% | mutex/rwsem | 95% | 1.009e+04 | 1.358e+04 | 1.35 | 1.14 | 0.66 | 0.58 | 257966 | 80 | 80 | 0 | osq_lock 83%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 2% |
| sng-mmaptorture | stress-ng | 99% | 9% | 90% | 4% | 21% | mutex/rwsem | 21% | 480.2 | 180.3 | 0.38 | 0.81 | 0.82 | 1.02 | 36447 | 69 | 69 | 0 | rwsem_spin_on_owner 7%, unmap_page_range 7%, vma_interval_tree_subtree_search 4% |
| api-pipe | real API (api_stress) | 99% | 91% | 8% | 91% | 97% | mutex/rwsem | 94% | 4.774e+05 | 4.524e+05 | 0.95 | 1.65 | 1.23 | 0.74 | 2232902 | 1622 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 1% |
| api-seek | real API (api_stress) | 99% | 89% | 9% | 91% | 97% | mutex/rwsem | 94% | 9.405e+05 | 9.22e+05 | 0.98 | 1.89 | 1.88 | 0.99 | 10345 | 918 | 0 | 0 | osq_lock 83%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 1% |
| wisp-pwrite2 | will-it-scale, processes | 98% | 82% | 16% | 84% | 97% | mutex/rwsem | 87% | 9.996e+05 | 6.644e+05 | 0.66 | 1.44 | 1.41 | 0.98 | 0 | 784 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, rwsem_spin_on_owner 1% |
| wisp-writeseek2 | will-it-scale, processes | 98% | 82% | 16% | 84% | 97% | mutex/rwsem | 87% | 9.939e+05 | 6.652e+05 | 0.67 | 1.39 | 1.06 | 0.76 | 0 | 954 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| wis-pwrite2 | will-it-scale, threads | 98% | 82% | 16% | 84% | 97% | mutex/rwsem | 87% | 9.826e+05 | 6.302e+05 | 0.64 | 1.12 | 3.15 | 2.83 | 23716495 | 153 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| sng-munmap | stress-ng | 98% | 88% | 11% | 90% | 93% | mutex/rwsem | 97% | 5.794e+05 | 3.842e+05 | 0.66 | 1.52 | 1.46 | 0.96 | 4982701 | 272 | 272 | 0 | osq_lock 79%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| wis-writeseek2 | will-it-scale, threads | 98% | 82% | 16% | 85% | 96% | mutex/rwsem | 88% | 9.252e+05 | 6.33e+05 | 0.68 | 1.48 | 2.91 | 1.97 | 10107056 | 22 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| sng-pty | stress-ng | 98% | 87% | 11% | 89% | 96% | mutex/rwsem | 93% | 105.6 | 478.3 | 4.53 | 1.32 | 1.34 | 1.01 | 4985 | 0 | 0 | 0 | osq_lock 81%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 2% |
| sng-netlink-task | stress-ng | 97% | 88% | 10% | 91% | 97% | mutex/rwsem | 94% | 5.911e+05 | 5.631e+05 | 0.95 | 1.56 | 1.56 | 1.00 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 1% |
| wis-dup1 | will-it-scale, threads | 97% | 97% | 0% | 99% | 99% | spinlock | 100% | 2.448e+06 | 1.125e+06 | 0.46 | 1.02 | 2.09 | 2.04 | 56108264 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 99%, _raw_spin_lock 0%, alloc_fd 0% |
| api-xattr | real API (api_stress) | 97% | 76% | 22% | 78% | 93% | mutex/rwsem | 84% | 1.794e+06 | 1.667e+06 | 0.93 | 1.91 | 1.82 | 0.96 | 0 | 0 | 0 | 0 | osq_lock 78%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| sng-chown | stress-ng | 97% | 87% | 11% | 86% | 97% | mutex/rwsem | 89% | 1.112e+05 | 9.449e+04 | 0.85 | 1.68 | 1.15 | 0.69 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 1% |
| pbe-ctl | perf bench epoll | 97% | 94% | 3% | 95% | 98% | mutex/rwsem | 97% | 1.618e+05 | 2.271e+04 | 0.14 | 1.37 | 2.39 | 1.74 | 10408147 | 249 | 249 | 0 | osq_lock 84%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 1% |
| wis-pwrite3 | will-it-scale, threads | 97% | 90% | 7% | 90% | 97% | mutex/rwsem | 93% | 2.231e+06 | 1.253e+06 | 0.56 | 1.60 | 1.34 | 0.83 | 20014864 | 176 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| wisp-pwrite3 | will-it-scale, processes | 97% | 90% | 7% | 90% | 97% | mutex/rwsem | 93% | 2.223e+06 | 1.263e+06 | 0.57 | 1.68 | 1.69 | 1.01 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| wis-open1 | will-it-scale, threads | 97% | 97% | 0% | 97% | 97% | spinlock | 100% | 2.198e+06 | 1.23e+06 | 0.56 | 1.02 | 1.79 | 1.75 | 53080586 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 97%, _raw_spin_lock 0%, init_file 0% |
| api-setfd | real API (api_stress) | 97% | 97% | 0% | 86% | 98% | spinlock | 88% | 1.812e+06 | 1.85e+06 | 1.02 | 1.18 | 3.26 | 2.75 | 40669669 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, fput 0%, _raw_spin_lock 0% |
| wisp-writeseek3 | will-it-scale, processes | 97% | 90% | 8% | 90% | 97% | mutex/rwsem | 93% | 2.131e+06 | 1.284e+06 | 0.60 | 1.48 | 1.53 | 1.04 | 0 | 0 | 0 | 0 | osq_lock 81%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| wis-open2 | will-it-scale, threads | 97% | 97% | 0% | 97% | 97% | spinlock | 100% | 2.144e+06 | 1.268e+06 | 0.59 | 1.06 | 1.81 | 1.71 | 55295633 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 97%, _raw_spin_lock 0%, init_file 0% |
| wis-lock2 | will-it-scale, threads | 97% | 97% | 0% | 98% | 98% | spinlock | 100% | 3.658e+06 | 2.805e+06 | 0.77 | 1.05 | 1.71 | 1.62 | 57503585 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, _raw_spin_lock 1%, posix_lock_inode 0% |
| sng-chmod | stress-ng | 97% | 86% | 11% | 86% | 97% | mutex/rwsem | 89% | 6362 | 5732 | 0.90 | 1.05 | 1.64 | 1.56 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| wis-writeseek3 | will-it-scale, threads | 97% | 88% | 9% | 89% | 96% | mutex/rwsem | 92% | 2.324e+06 | 1.337e+06 | 0.58 | 1.36 | 1.25 | 0.92 | 20107195 | 168 | 0 | 0 | osq_lock 81%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| sng-membarrier | stress-ng | 97% | 87% | 10% | 90% | 96% | mutex/rwsem | 94% | 628.3 | 2071 | 3.30 | 0.98 | 0.98 | 1.00 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 1% |
| sng-handle | stress-ng | 97% | 97% | 0% | 87% | 98% | spinlock | 89% | 1.493e+05 | 1.49e+05 | 1.00 | 1.13 | 1.08 | 0.95 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, _raw_spin_lock 0%, lockref_put_return 0% |
| wis-open3 | will-it-scale, threads | 97% | 97% | 0% | 96% | 96% | spinlock | 100% | 2.318e+06 | 1.258e+06 | 0.54 | 1.02 | 1.79 | 1.76 | 54845357 | 71 | 0 | 0 | native_queued_spin_lock_slowpath 95%, lockref_put_return 1%, _raw_spin_lock 0% |
| wis-signal1 | will-it-scale, threads | 96% | 96% | 0% | 98% | 98% | spinlock | 100% | 1.009e+06 | 6.376e+05 | 0.63 | 1.04 | 0.99 | 0.95 | 18189092 | 1366 | 1366 | 0 | native_queued_spin_lock_slowpath 97%, _raw_spin_lock_irq 0%, apparmor_task_kill 0% |
| sng-fstat | stress-ng | 96% | 96% | 0% | 98% | 98% | spinlock | 100% | 2.667 | 10.66 | 4.00 | 1.00 | 1.00 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, _copy_to_user 0%, entry_SYSCALL_64 0% |
| wisp-unlink2 | will-it-scale, processes | 96% | 95% | 2% | 92% | 92% | spinlock | 100% | 1.235e+06 | 7.167e+05 | 0.58 | 1.04 | 1.11 | 1.07 | 3081422 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 90%, _raw_spin_lock 2%, dquot_free_inode 0% |
| wisp-fallocate1 | will-it-scale, processes | 96% | 96% | 0% | 97% | 97% | spinlock | 100% | 2.153e+06 | 1.083e+06 | 0.50 | 1.03 | 1.83 | 1.77 | 47266857 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __srcu_read_unlock 1%, dquot_add_space 0% |
| wis-lock1 | will-it-scale, threads | 96% | 96% | 0% | 98% | 98% | spinlock | 100% | 9.495e+06 | 6.237e+06 | 0.66 | 0.98 | 2.80 | 2.86 | 104759374 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 97%, _raw_spin_lock 0%, fput 0% |
| wisp-fallocate2 | will-it-scale, processes | 96% | 96% | 0% | 97% | 97% | spinlock | 100% | 2.224e+06 | 1.103e+06 | 0.50 | 0.97 | 1.76 | 1.82 | 46254382 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __srcu_read_unlock 1%, dquot_add_space 0% |
| api-ofd | real API (api_stress) | 96% | 96% | 0% | 97% | 98% | spinlock | 99% | 1.49e+06 | 9.684e+05 | 0.65 | 1.19 | 2.59 | 2.17 | 22605261 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, posix_test_lock 1%, _copy_to_user 0% |
| wis-pthread_mutex1 | will-it-scale, threads | 96% | 96% | 0% | 96% | 96% | spinlock | 100% | 1.445e+07 | 1.059e+07 | 0.73 | 1.05 | 1.39 | 1.32 | 37009432 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 95%, pthread_mutex_lock 1%, futex_hash 0% |
| wis-fallocate1 | will-it-scale, threads | 96% | 96% | 0% | 96% | 96% | spinlock | 100% | 2.159e+06 | 1.07e+06 | 0.50 | 1.06 | 1.84 | 1.75 | 47006015 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __srcu_read_unlock 1%, dquot_add_space 0% |
| wis-fallocate2 | will-it-scale, threads | 96% | 96% | 0% | 97% | 97% | spinlock | 100% | 2.226e+06 | 1.106e+06 | 0.50 | 0.97 | 1.75 | 1.80 | 46227641 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __srcu_read_unlock 0%, dquot_add_space 0% |
| wis-pthread_mutex3 | will-it-scale, threads | 96% | 96% | 0% | 96% | 96% | spinlock | 100% | 1.299e+07 | 1.132e+07 | 0.87 | 1.18 | 1.31 | 1.12 | 37935036 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, pthread_mutex_lock 1%, futex_hash 0% |
| wis-pthread_mutex4 | will-it-scale, threads | 96% | 96% | 0% | 96% | 96% | spinlock | 100% | 1.523e+07 | 1.11e+07 | 0.73 | 1.12 | 1.29 | 1.15 | 37028092 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, pthread_mutex_lock 1%, futex_hash 0% |
| wis-pthread_mutex5 | will-it-scale, threads | 95% | 95% | 0% | 95% | 95% | spinlock | 100% | 1.449e+07 | 1.269e+07 | 0.88 | 0.83 | 1.16 | 1.39 | 37865075 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 95%, pthread_mutex_lock 1%, futex_hash_put 1% |
| sng-xattr | stress-ng | 95% | 95% | 0% | 87% | 96% | spinlock | 91% | 67.17 | 63.85 | 0.95 | 1.00 | 1.00 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, strcmp 0%, shmem_xattr_handler_set 0% |
| sng-zombie | stress-ng | 95% | 95% | 0% | 88% | 95% | spinlock | 93% | 1.501e+06 | 1.447e+06 | 0.96 | 0.95 | 1.53 | 1.61 | 7914148 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 93%, put_pid 1%, get_task_pid 1% |
| sng-rename | stress-ng | 94% | 94% | 0% | 94% | 94% | spinlock | 99% | 5.216e+05 | 4.761e+05 | 0.91 | 0.80 | 0.78 | 0.97 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 71%, osq_lock 19%, __raw_callee_save___kvm_vcpu_is_preempted 3% |
| wisp-mmap1 | will-it-scale, processes | 94% | 94% | 0% | 91% | 91% | spinlock | 100% | 2.702e+06 | 2.101e+06 | 0.78 | 1.16 | 0.91 | 0.78 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 91%, percpu_counter_add_batch 1%, unmap_page_range 0% |
| sng-dnotify | stress-ng | 94% | 87% | 7% | 87% | 91% | mutex/rwsem | 96% | 5.345e+04 | 5.054e+04 | 0.95 | 1.47 | 1.47 | 1.00 | 3073 | 0 | 0 | 0 | osq_lock 77%, __raw_callee_save___kvm_vcpu_is_preempted 11%, mutex_spin_on_owner 1% |
| wis-unlink2 | will-it-scale, threads | 94% | 94% | 0% | 91% | 91% | spinlock | 100% | 1.232e+06 | 6.96e+05 | 0.57 | 1.05 | 1.11 | 1.06 | 6344528 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 89%, _raw_spin_lock 2%, generic_permission 0% |
| wisp-mmap2 | will-it-scale, processes | 94% | 94% | 0% | 90% | 91% | spinlock | 99% | 2.659e+06 | 2.03e+06 | 0.76 | 1.16 | 0.92 | 0.79 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 91%, percpu_counter_add_batch 1%, unmap_page_range 1% |
| sng-sockfd | stress-ng | 94% | 94% | 0% | 78% | 94% | spinlock | 84% | 1.041e+06 | 9.911e+05 | 0.95 | 1.07 | 2.02 | 1.89 | 24766691 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 93%, _raw_spin_lock 1%, lockref_put_return 0% |
| sng-ptrace | stress-ng | 94% | 94% | 0% | 72% | 96% | spinlock | 75% | 1.287e+06 | 9.91e+05 | 0.77 | 1.33 | 1.28 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, _raw_read_lock 1%, _raw_read_unlock 1% |
| sng-touch | stress-ng | 93% | 92% | 1% | 14% | 94% | spinlock | 15% | 3.384e+05 | 3.355e+05 | 0.99 | 1.32 | 1.10 | 0.83 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, __percpu_counter_sum 1%, lockref_put_return 0% |
| wisp-pread2 | will-it-scale, processes | 93% | 93% | 0% | 94% | 94% | spinlock | 99% | 2.374e+06 | 1.58e+06 | 0.67 | 1.03 | 0.99 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, shmem_file_read_iter 1%, filemap_get_entry 1% |
| wis-pread2 | will-it-scale, threads | 93% | 93% | 0% | 95% | 95% | spinlock | 100% | 2.33e+06 | 1.627e+06 | 0.70 | 1.02 | 0.95 | 0.93 | 17 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, shmem_file_read_iter 1%, filemap_get_entry 1% |
| wis-readseek2 | will-it-scale, threads | 93% | 93% | 0% | 93% | 94% | spinlock | 99% | 2.401e+06 | 1.506e+06 | 0.63 | 1.07 | 0.99 | 0.93 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, filemap_get_entry 1%, shmem_file_read_iter 1% |
| sng-umask | stress-ng | 93% | 93% | 0% | 85% | 95% | spinlock | 90% | 698.2 | 635.9 | 0.91 | 1.36 | 1.12 | 0.82 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, __percpu_counter_sum 1%, _raw_spin_lock 0% |
| sng-dirmany | stress-ng | 93% | 93% | 0% | 92% | 92% | spinlock | 100% | 8.514e+05 | 8.395e+05 | 0.99 | 1.05 | 1.30 | 1.24 | 10476293 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 91%, _raw_spin_lock 1%, __d_lookup_rcu 0% |
| sng-full | stress-ng | 93% | 93% | 0% | 84% | 84% | spinlock | 100% | 1.964e+06 | 1.92e+06 | 0.98 | 1.12 | 1.05 | 0.94 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 84%, lockref_put_return 3%, lockref_get_not_dead 2% |
| sng-dentry | stress-ng | 93% | 92% | 1% | 94% | 94% | spinlock | 100% | 1.023e+05 | 9.899e+04 | 0.97 | 0.83 | 0.83 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, __percpu_counter_sum 1%, shmem_statfs 0% |
| sng-shm | stress-ng | 93% | 93% | 0% | 80% | 89% | spinlock | 90% | 3705 | 3382 | 0.91 | 1.16 | 1.58 | 1.37 | 16128682 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 88%, asm_exc_page_fault 1%, copy_page_range 1% |
| wisp-readseek2 | will-it-scale, processes | 92% | 92% | 0% | 93% | 94% | spinlock | 99% | 2.45e+06 | 1.543e+06 | 0.63 | 1.00 | 0.99 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, shmem_file_read_iter 1%, filemap_get_entry 1% |
| sng-rlimit | stress-ng | 92% | 92% | 0% | 90% | 91% | spinlock | 99% | 16 | 64.04 | 4.00 | 1.00 | 1.00 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 91%, lockref_put_return 1%, lockref_get_not_dead 1% |
| sng-link | stress-ng | 92% | 92% | 0% | 95% | 95% | spinlock | 100% | 31.6 | 29.01 | 0.92 | 0.90 | 0.89 | 1.00 | 17 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, __percpu_counter_sum 1%, _raw_spin_lock 0% |
| sng-unlink | stress-ng | 92% | 89% | 2% | 50% | 79% | spinlock | 64% | 770.8 | 667.4 | 0.87 | 1.09 | 1.19 | 1.10 | 11391475 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 71%, rwsem_spin_on_owner 6%, generic_permission 2% |
| sng-mknod | stress-ng | 91% | 90% | 1% | 91% | 97% | spinlock | 94% | 4.398e+04 | 3.646e+04 | 0.83 | 1.17 | 1.10 | 0.94 | 20840 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, down_read 0%, _raw_spin_lock 0% |
| sng-schedpolicy | stress-ng | 90% | 80% | 11% | 82% | 91% | mutex/rwsem | 90% | 8.08e+05 | 6.854e+05 | 0.85 | 1.40 | 1.39 | 0.99 | 0 | 0 | 0 | 0 | osq_lock 77%, __raw_callee_save___kvm_vcpu_is_preempted 12%, mutex_spin_on_owner 1% |
| sng-msync | stress-ng | 90% | 90% | 0% | 79% | 82% | spinlock | 96% | 1.483e+06 | 1.967e+06 | 1.33 | 1.02 | 0.98 | 0.96 | 38 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 81%, entry_SYSCALL_64 1%, do_syscall_64 1% |
| sng-mlock | stress-ng | 90% | 89% | 1% | 2% | 75% | spinlock | 3% | 6.787e+04 | 1.166e+05 | 1.72 | 1.02 | 0.99 | 0.98 | 602758 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 74%, unmap_page_range 1%, mlock_folio_batch 1% |
| sng-acct | stress-ng | 90% | 14% | 76% | 11% | 14% | spinlock | 81% | 3.021e+04 | 2.904e+04 | 0.96 | - | - | - | - | - | - | - | __refill_objects_node 5%, native_queued_spin_lock_slowpath 5%, copy_page_range 4% |
| sng-seal | stress-ng | 89% | 89% | 0% | 84% | 84% | spinlock | 100% | 8.384e+05 | 7.97e+05 | 0.95 | 1.11 | 1.52 | 1.37 | 14212950 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 83%, _raw_spin_lock 1%, entry_SYSCALL_64 1% |
| sng-filename | stress-ng | 89% | 89% | 0% | 74% | 76% | spinlock | 97% | 6.985e+04 | 8.012e+04 | 1.15 | 1.07 | 1.10 | 1.03 | 8522565 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 75%, lockref_put_return 5%, lockref_get_not_dead 4% |
| sng-sockdiag | stress-ng | 89% | 89% | 0% | 90% | 90% | spinlock | 99% | 8.326e+07 | 8.069e+07 | 0.97 | 0.94 | 0.94 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 70%, _raw_spin_lock 19%, memcpy 1% |
| vms-small-allocs-mt | vm-scalability | 88% | 73% | 15% | - | - | mutex/rwsem | 91% | - | - | - | - | - | - | - | - | - | - | osq_lock 76%, __raw_callee_save___kvm_vcpu_is_preempted 12%, do_access 2% |
| sng-affinity | stress-ng | 88% | 88% | 0% | 0% | 56% | spinlock | 0% | 6.692e+05 | 6.539e+05 | 0.98 | 1.01 | 0.97 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 53%, smp_call_function_many_cond 4%, unmap_page_range 3% |
| vms-small-allocs | vm-scalability | 88% | 76% | 12% | 79% | 82% | mutex/rwsem | 97% | 2.494e+07 | 1.965e+07 | 0.79 | 1.60 | 2.77 | 1.73 | 8993258 | 0 | 0 | 0 | osq_lock 69%, __raw_callee_save___kvm_vcpu_is_preempted 11%, do_access 5% |
| sng-sigstop | stress-ng | 88% | 88% | 0% | 82% | 84% | spinlock | 97% | 1.91e+06 | 2.5e+06 | 1.31 | 1.06 | 1.01 | 0.95 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 83%, inc_rlimit_get_ucounts 1%, dec_rlimit_put_ucounts 1% |
| sng-io | stress-ng | 87% | 86% | 1% | 85% | 96% | spinlock | 89% | 1.39e+04 | 1.145e+04 | 0.82 | 1.21 | 1.11 | 0.92 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 95%, down_read 1%, _raw_spin_lock 0% |
| sng-msg | stress-ng | 87% | 14% | 73% | 14% | 15% | spinlock | 88% | 1.73e+07 | 1.829e+07 | 1.06 | - | - | - | - | - | - | - | native_queued_spin_lock_slowpath 12%, ipc_obtain_object_check 6%, percpu_counter_add_batch 6% |
| sng-fsize | stress-ng | 86% | 86% | 0% | 82% | 89% | spinlock | 93% | 2.115e+05 | 2.108e+05 | 1.00 | 1.02 | 1.01 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 88%, shmem_add_to_page_cache 1%, lru_gen_add_folio 0% |
| sng-dev-shm | stress-ng | 84% | 84% | 0% | 69% | 73% | spinlock | 94% | 43.67 | 128.3 | 2.94 | 0.94 | 1.09 | 1.16 | 9014091 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 73%, copy_mc_enhanced_fast_string 6%, shmem_get_folio_gfp 4% |
| pbe-wait | perf bench epoll | 83% | 73% | 10% | 82% | 94% | mutex/rwsem | 88% | 3.86e+04 | 7733 | 0.20 | 1.01 | 1.03 | 1.02 | 0 | 0 | 0 | 0 | osq_lock 79%, __raw_callee_save___kvm_vcpu_is_preempted 12%, mutex_spin_on_owner 1% |
| sng-mremap | stress-ng | 83% | 83% | 0% | 57% | 64% | spinlock | 89% | 750.8 | 5932 | 7.90 | 1.12 | 1.09 | 0.98 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 59%, stress_mmap_check 11%, stress_mmap_set 8% |
| sng-fd-abuse | stress-ng | 82% | 81% | 2% | 71% | 71% | spinlock | 99% | 5.152e+07 | 4.918e+07 | 0.95 | 1.06 | 1.72 | 1.62 | 15788295 | 1 | 1 | 0 | native_queued_spin_lock_slowpath 70%, entry_SYSCALL_64 3%, do_syscall_64 3% |
| sng-fcntl | stress-ng | 82% | 82% | 0% | 82% | 92% | spinlock | 90% | 1.256e+05 | 8.648e+04 | 0.69 | 1.16 | 1.07 | 0.92 | 152168 | 375 | 12 | 0 | native_queued_spin_lock_slowpath 91%, _raw_spin_lock 1%, entry_SYSCALL_64 1% |
| sng-vfork | stress-ng | 80% | 80% | 0% | 79% | 80% | spinlock | 98% | 1.615e+05 | 1.724e+05 | 1.07 | 1.05 | 1.03 | 0.98 | 966731 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 77%, sched_balance_find_dst_group 1%, queued_write_lock_slowpath 1% |
| sng-file-ioctl | stress-ng | 79% | 79% | 0% | 73% | 80% | spinlock | 91% | 5.034e+04 | 5.368e+04 | 1.07 | 1.02 | 1.03 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 80%, shmem_get_folio_gfp 3%, shmem_fallocate 1% |
| wis-page_fault3 | will-it-scale, threads | 79% | 15% | 65% | 0% | 1% | - | 22% | 1.376e+07 | 1.213e+07 | 0.88 | - | - | - | - | - | - | - | asm_exc_page_fault 36%, sync_regs 12%, testcase 12% |
| sng-fault | stress-ng | 79% | 79% | 0% | 63% | 63% | spinlock | 100% | 3.948e+05 | 6.486e+05 | 1.64 | 1.13 | 1.08 | 0.96 | 8062614 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 61%, asm_exc_page_fault 2%, _raw_spin_lock 2% |
| sng-ioprio | stress-ng | 79% | 79% | 0% | 65% | 78% | spinlock | 84% | 1.831e+05 | 2.845e+05 | 1.55 | 1.00 | 0.95 | 0.96 | 4 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 60%, _raw_spin_lock 18%, __do_sys_ioprio_get 6% |
| sng-wait | stress-ng | 79% | 79% | 0% | 74% | 74% | spinlock | 100% | 4.178e+04 | 7.873e+04 | 1.88 | 0.98 | 1.00 | 1.02 | 7 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 72%, apparmor_task_kill 4%, _raw_read_lock 1% |
| sng-filehole | stress-ng | 78% | 78% | 0% | 55% | 55% | spinlock | 100% | 2.594e+06 | 4.937e+06 | 1.90 | 1.10 | 1.05 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 54%, stress_filehole_io 6%, page_counter_uncharge 2% |
| sng-procfs | stress-ng | 78% | 73% | 4% | 49% | 66% | spinlock | 74% | 2533 | 2657 | 1.05 | 0.79 | 0.85 | 1.07 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 65%, established_get_first 5%, proc_reg_read_iter 4% |
| ub-execl | UnixBench | 77% | 64% | 14% | 54% | 75% | mutex/rwsem | 72% | 2.985e+04 | 2.724e+04 | 0.91 | 1.08 | 1.05 | 0.98 | 10486228 | 494 | 494 | 0 | osq_lock 62%, __raw_callee_save___kvm_vcpu_is_preempted 10%, rwsem_spin_on_owner 2% |
| vms-mmap-pread-rand-mt | vm-scalability | 77% | 76% | 0% | 94% | 94% | spinlock | 101% | 1.03e+07 | 3.31e+06 | 0.32 | 1.07 | 1.34 | 1.25 | 102632993 | 768 | 0 | 0 | native_queued_spin_lock_slowpath 94%, page_vma_mapped_walk 1%, __filemap_add_folio 0% |
| sng-memfd | stress-ng | 76% | 76% | 0% | 54% | 58% | spinlock | 93% | 1012 | 3222 | 3.18 | 1.06 | 1.09 | 1.03 | 10476772 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 56%, shmem_add_to_page_cache 4%, asm_exc_page_fault 2% |
| sng-fpunch | stress-ng | 75% | 75% | 1% | 61% | 68% | spinlock | 91% | 3.324e+05 | 1.217e+06 | 3.66 | 1.12 | 1.08 | 0.97 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 45%, rwsem_spin_on_owner 16%, do_syscall_64 3% |
| sng-copy-file | stress-ng | 75% | 75% | 0% | 53% | 65% | spinlock | 80% | 4.663e+04 | 5.675e+04 | 1.22 | 1.07 | 0.92 | 0.86 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 65%, folio_unlock 21%, memcpy 5% |
| sng-vforkmany | stress-ng | 74% | 74% | 0% | 51% | 79% | spinlock | 65% | 2.901e+05 | 3.458e+05 | 1.19 | 1.02 | 0.99 | 0.97 | 713100 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 75%, queued_write_lock_slowpath 1%, sched_balance_find_dst_group 1% |
| sng-clock | stress-ng | 74% | 74% | 0% | 66% | 68% | spinlock | 97% | 1.875e+05 | 2.146e+05 | 1.15 | 1.06 | 1.05 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 63%, ktime_get_update_offsets_now 15%, _raw_spin_lock_irqsave 5% |
| sng-rawudp | stress-ng | 73% | 72% | 1% | 59% | 61% | spinlock | 97% | 3.113e+05 | 8.746e+04 | 0.28 | 0.97 | 1.04 | 1.07 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 56%, sock_rfree 5%, _raw_spin_lock_irqsave 4% |
| sng-race-sched | stress-ng | 72% | 15% | 58% | 9% | 20% | spinlock | 45% | 5540 | 4112 | 0.74 | - | - | - | - | - | - | - | native_queued_spin_lock_slowpath 11%, _raw_spin_lock_irqsave 6%, do_syscall_64 2% |
| sng-dirdeep | stress-ng | 69% | 68% | 1% | 87% | 93% | spinlock | 94% | 1.003e+05 | 1.832e+04 | 0.18 | 1.00 | 1.00 | 1.00 | 1745 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 93%, __d_lookup_rcu 3%, link_path_walk 1% |
| sng-sysinfo | stress-ng | 68% | 68% | 0% | 62% | 72% | spinlock | 86% | 1.565e+04 | 9374 | 0.60 | 1.09 | 1.08 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 71%, lockref_put_return 2%, down_read 2% |
| sng-physpage | stress-ng | 68% | 66% | 2% | 65% | 67% | mutex/rwsem | 97% | 1.032e+06 | 1.105e+06 | 1.07 | 1.09 | 1.14 | 1.04 | 0 | 0 | 0 | 0 | osq_lock 50%, __raw_callee_save___kvm_vcpu_is_preempted 7%, _raw_spin_lock 4% |
| sng-secretmem | stress-ng | 63% | 63% | 0% | 64% | 64% | spinlock | 101% | 2.289e+05 | 1.222e+05 | 0.53 | 1.08 | 1.06 | 0.98 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 63%, smp_call_function_many_cond 19%, native_flush_tlb_one_user 3% |
| sng-dir | stress-ng | 62% | 61% | 2% | 56% | 56% | spinlock | 100% | 1.718e+05 | 1.738e+05 | 1.01 | 0.54 | 0.58 | 1.09 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 54%, apparmor_file_free_security 5%, apparmor_file_alloc_security 5% |
| wis-page_fault2 | will-it-scale, threads | 61% | 11% | 50% | 0% | 1% | spinlock | 29% | 1.999e+06 | 3.647e+06 | 1.82 | - | - | - | - | - | - | - | copy_mc_enhanced_fast_string 30%, xas_load 16%, asm_exc_page_fault 6% |
| vms-mmap-xread-rand-mt | vm-scalability | 59% | 59% | 0% | 96% | 96% | spinlock | 129% | 1.112e+07 | 3.774e+06 | 0.34 | 0.98 | 1.49 | 1.52 | 92836106 | 13 | 0 | 0 | native_queued_spin_lock_slowpath 95%, __filemap_add_folio 0%, folio_add_lru 0% |
| wis-page_fault1 | will-it-scale, threads | 59% | 14% | 45% | 8% | 31% | spinlock | 27% | 2.991e+06 | 4.328e+06 | 1.45 | 1.08 | 0.99 | 0.92 | 0 | 0 | 0 | 0 | _raw_spin_lock 30%, charge_memcg 14%, asm_exc_page_fault 7% |
| vms-mremap-xread-rand-mt | vm-scalability | 58% | 58% | 0% | 96% | 96% | spinlock | 100% | 2.225e+07 | 7.451e+06 | 0.33 | 1.04 | 1.40 | 1.34 | 85354285 | 773 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __filemap_add_folio 1%, smp_call_function_many_cond 0% |
| wisp-brk1 | will-it-scale, processes | 57% | 57% | 0% | 36% | 36% | spinlock | 100% | 1.837e+07 | 5.368e+07 | 2.92 | 1.00 | 0.94 | 0.94 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 35%, __refill_objects_node 3%, mas_wr_node_store 3% |
| sng-rawpkt | stress-ng | 56% | 56% | 0% | 44% | 49% | spinlock | 90% | 4.963e+05 | 8.726e+04 | 0.18 | 1.06 | 1.10 | 1.04 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 47%, packet_rcv 38%, sk_skb_reason_drop 2% |
| sng-fd-fork | stress-ng | 55% | 3% | 52% | 2% | 2% | spinlock | 72% | 2873 | 7077 | 2.46 | - | - | - | - | - | - | - | fput_close 37%, filp_flush 25%, dup_fd 22% |
| sng-bigheap | stress-ng | 54% | 54% | 0% | 0% | 3% | spinlock | 0% | 1.234e+05 | 1.132e+05 | 0.92 | - | - | - | - | - | - | - | sched_core_idle_cpu 7%, 0x0000000000010e01 4%, free_pcppages_bulk 4% |
| sng-rawsock | stress-ng | 53% | 53% | 0% | 50% | 55% | spinlock | 91% | 9.068e+06 | 1.159e+07 | 1.28 | 0.98 | 1.22 | 1.24 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 51%, raw_local_deliver 19%, __sock_queue_rcv_skb 3% |
| wisp-brk2 | will-it-scale, processes | 52% | 52% | 0% | 28% | 28% | spinlock | 100% | 1.679e+07 | 5.193e+07 | 3.09 | 1.00 | 0.94 | 0.94 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 27%, __vma_start_exclude_readers 4%, __refill_objects_node 3% |
| sng-hrtimers | stress-ng | 52% | 49% | 3% | 0% | 5% | spinlock | 0% | 1.013e+06 | 3.465e+06 | 3.42 | - | - | - | - | - | - | - | intel_pmu_disable_all 8%, 0x000000000002c8b5 5%, update_sd_lb_stats.constprop.0 4% |
| sng-fanotify | stress-ng | 52% | 42% | 11% | - | - | spinlock | 0% | 1.695e+06 | - | - | - | - | - | - | - | - | - | sync_regs 6%, default_idle 5%, collect_percpu_times 4% |
| vms-mmap-xread-seq-mt | vm-scalability | 51% | 51% | 0% | 9% | 10% | spinlock | 96% | 2.215e+08 | 8.276e+08 | 3.74 | - | - | - | - | - | - | - | do_rw_once 52%, do_access 31%, native_queued_spin_lock_slowpath 9% |
| sng-mmapmany | stress-ng | 51% | 47% | 4% | 0% | 43% | spinlock | 1% | 5.656e+05 | 6.113e+05 | 1.08 | 1.12 | 0.75 | 0.67 | 80051 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 41%, __refill_objects_node 3%, page_counter_uncharge 3% |
| sng-brk | stress-ng | 50% | 45% | 5% | 0% | 5% | spinlock | 0% | 2.062e+06 | 2.539e+06 | 1.23 | - | - | - | - | - | - | - | perf_adjust_freq_unthr_context 6%, _raw_spin_lock 5%, asm_exc_page_fault 5% |
| sng-open | stress-ng | 49% | 47% | 2% | 51% | 51% | spinlock | 99% | 1.237e+06 | 1.569e+06 | 1.27 | 1.12 | 0.84 | 0.75 | 15012373 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 48%, lockref_get_not_dead 6%, lockref_put_return 6% |
| wisp-tlb_flush2 | will-it-scale, processes | 49% | 49% | 0% | 36% | 36% | spinlock | 100% | 4.397e+06 | 1.332e+07 | 3.03 | 0.99 | 0.99 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 35%, asm_exc_page_fault 11%, sync_regs 6% |
| sng-session | stress-ng | 48% | 47% | 1% | 40% | 40% | spinlock | 99% | 1.286e+04 | 1.75e+04 | 1.36 | 0.98 | 0.98 | 1.00 | 534433 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 16%, osq_lock 11%, _raw_spin_lock_irqsave 6% |
| wisp-lock2 | will-it-scale, processes | 48% | 48% | 0% | 49% | 54% | spinlock | 91% | 1.049e+06 | 3.712e+05 | 0.35 | 0.96 | 0.91 | 0.95 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 49%, _raw_spin_lock 3%, posix_locks_conflict 3% |
| sng-mmapfiles | stress-ng | 48% | 48% | 0% | 0% | 7% | spinlock | 0% | 4.043e+05 | 2.21e+06 | 5.47 | - | - | - | - | - | - | - | _raw_spin_lock 7%, __memcg_slab_free_hook 4%, __vma_start_exclude_readers 4% |
| vms-shm-xread-rand-mt | vm-scalability | 46% | 46% | 0% | 12% | 12% | spinlock | 100% | 4.635e+06 | 1.584e+07 | 3.42 | - | - | - | - | - | - | - | do_access 83%, native_queued_spin_lock_slowpath 12%, do_rw_once 1% |
| wisp-page_fault1 | will-it-scale, processes | 45% | 45% | 0% | 48% | 48% | spinlock | 99% | 3.005e+06 | 7.109e+06 | 2.37 | 1.08 | 1.02 | 0.95 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 26%, _raw_spin_lock 22%, testcase 10% |
| sng-sigchld | stress-ng | 45% | 35% | 10% | 39% | 40% | mutex/rwsem | 96% | 4.301e+04 | 6.812e+04 | 1.58 | 1.15 | 1.02 | 0.89 | 2460162 | 0 | 0 | 0 | osq_lock 23%, native_queued_spin_lock_slowpath 6%, rwsem_spin_on_owner 4% |
| sng-mutex | stress-ng | 44% | 44% | 0% | 0% | 6% | spinlock | 0% | 1.195e+06 | 7.827e+05 | 0.65 | - | - | - | - | - | - | - | smp_call_function_many_cond 5%, lapic_next_deadline 4%, folio_remove_rmap_ptes 4% |
| sng-getdent | stress-ng | 43% | 43% | 0% | 42% | 42% | rwlock | 100% | 1.195e+06 | 1.419e+06 | 1.19 | 0.97 | 0.80 | 0.83 | 87456 | 0 | 0 | 0 | _raw_read_unlock 40%, _raw_read_lock 40%, __d_lookup 2% |
| sng-pthread | stress-ng | 43% | 35% | 8% | 19% | 28% | spinlock | 69% | 1.607e+05 | 2.325e+05 | 1.45 | 0.99 | 0.96 | 0.97 | 470085 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 21%, _raw_spin_lock 4%, sched_balance_find_dst_group 3% |
| sng-forkheavy | stress-ng | 42% | 34% | 8% | 0% | 22% | spinlock | 2% | 435.6 | 307.9 | 0.71 | 0.95 | 0.98 | 1.03 | 19473 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 11%, mas_next_slot 6%, lzma_main 6% |
| vms-shm-pread-rand-mt | vm-scalability | 42% | 15% | 28% | 1% | 1% | - | 71% | 2.316e+06 | 5.912e+06 | 2.55 | - | - | - | - | - | - | - | do_access 89%, page_vma_mapped_walk 2%, set_tlb_ubc_flush_pending.isra.0 1% |
| sng-pidfd | stress-ng | 41% | 33% | 8% | 36% | 38% | mutex/rwsem | 96% | 4.188e+04 | 6.623e+04 | 1.58 | 1.06 | 0.96 | 0.90 | 2575220 | 0 | 0 | 0 | osq_lock 22%, native_queued_spin_lock_slowpath 5%, rwsem_spin_on_owner 4% |
| vms-lru-file-mmap-read | vm-scalability | 40% | 40% | 0% | 32% | 51% | spinlock | 63% | 9.896e+07 | 9.766e+07 | 0.99 | 0.99 | 1.00 | 1.01 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 50%, kernel_init_pages 20%, do_rw_once 4% |
| sng-exit-group | stress-ng | 39% | 37% | 2% | 36% | 37% | spinlock | 96% | 2434 | 7298 | 3.00 | 1.03 | 0.81 | 0.79 | 438306 | 12231 | 0 | 0 | native_queued_spin_lock_slowpath 33%, pvclock_clocksource_read_nowd 2%, sched_balance_find_dst_group 2% |
| sng-sockmany | stress-ng | 37% | 37% | 0% | 48% | 49% | spinlock | 97% | 4.723e+04 | 5.182e+04 | 1.10 | 1.28 | 1.45 | 1.13 | 0 | 0 | 0 | 0 | __inet_check_established 27%, native_queued_spin_lock_slowpath 26%, _raw_spin_lock_bh 22% |
| sng-dynlib | stress-ng | 36% | 36% | 0% | 33% | 34% | mutex/rwsem | 99% | 1.755e+04 | 2.386e+04 | 1.36 | 0.89 | 0.95 | 1.07 | 2338051 | 394 | 394 | 0 | osq_lock 19%, next_uptodate_folio 12%, native_queued_spin_lock_slowpath 6% |
| vms-anon-r-rand-mt | vm-scalability | 36% | 3% | 32% | 6% | 6% | spinlock | 100% | 8.809e+07 | 8.875e+07 | 1.01 | - | - | - | - | - | - | - | asm_exc_page_fault 36%, sync_regs 18%, do_access 16% |
| sng-daemon | stress-ng | 36% | 20% | 15% | 12% | 19% | mutex/rwsem | 64% | 3.958e+04 | 2.846e+04 | 0.72 | - | - | - | - | - | - | - | osq_lock 10%, folios_put_refs 10%, unmap_page_range 8% |
| vms-lru-file-mmap-read-rand | vm-scalability | 33% | 33% | 0% | 65% | 65% | spinlock | 103% | 4.447e+07 | 1.045e+07 | 0.23 | 1.02 | 1.03 | 1.00 | 372774 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 65%, smp_call_function_many_cond 14%, __filemap_add_folio 5% |
| ub-spawn | UnixBench | 32% | 32% | 0% | 20% | 26% | spinlock | 76% | 6.101e+04 | 9.239e+04 | 1.51 | 1.04 | 1.02 | 0.98 | 1649562 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 20%, next_uptodate_folio 11%, folios_put_refs 7% |
| sng-sync-file | stress-ng | 31% | 31% | 0% | 21% | 31% | spinlock | 69% | 118.6 | 755.7 | 6.37 | 1.02 | 1.02 | 1.00 | 0 | 0 | 0 | 0 | shmem_add_to_page_cache 39%, native_queued_spin_lock_slowpath 30%, __rcu_read_lock 7% |
| wisp-page_fault2 | will-it-scale, processes | 31% | 31% | 0% | 30% | 32% | spinlock | 93% | 1.99e+06 | 3.907e+06 | 1.96 | 1.02 | 0.99 | 0.97 | 2025389 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 32%, copy_mc_enhanced_fast_string 22%, xas_load 11% |
| wisp-tlb_flush1 | will-it-scale, processes | 29% | 29% | 0% | 13% | 13% | spinlock | 100% | 2.698e+06 | 9.453e+06 | 3.50 | - | - | - | - | - | - | - | native_queued_spin_lock_slowpath 12%, copy_mc_enhanced_fast_string 10%, asm_exc_page_fault 9% |
| sng-env | stress-ng | 29% | 29% | 0% | 8% | 33% | spinlock | 24% | 5589 | 5066 | 0.91 | 1.02 | 0.99 | 0.97 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 19%, asm_exc_page_fault 17%, _raw_spin_lock 14% |
| sng-mmapcow | stress-ng | 29% | 28% | 0% | 12% | 21% | spinlock | 54% | 2.261e+06 | 3.91e+06 | 1.73 | 0.92 | 0.95 | 1.04 | 38171 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 21%, shmem_add_to_page_cache 17%, down_write_killable 7% |
| sng-chdir | stress-ng | 27% | 27% | 0% | 98% | 98% | spinlock | 100% | 275.6 | 129.6 | 0.47 | 2.05 | 1.95 | 0.95 | 522910 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 97%, lockref_put_return 0%, _raw_spin_lock 0% |
| sng-sighup | stress-ng | 25% | 24% | 1% | 21% | 23% | mutex/rwsem | 94% | 2.089e+04 | 3.238e+04 | 1.55 | 1.14 | 1.05 | 0.92 | 1792011 | 0 | 0 | 0 | osq_lock 11%, folios_put_refs 6%, unmap_page_range 6% |
| sng-locka | stress-ng | 24% | 24% | 0% | 24% | 27% | spinlock | 91% | 3.043e+06 | 4.767e+06 | 1.57 | 1.03 | 1.07 | 1.03 | 0 | 0 | 0 | 0 | posix_lock_inode 62%, native_queued_spin_lock_slowpath 24%, _raw_spin_lock 3% |
| sng-ring-pipe | stress-ng | 24% | 24% | 0% | 24% | 25% | spinlock | 98% | 3.296e+06 | 1.191e+07 | 3.61 | 1.02 | 1.04 | 1.02 | 0 | 0 | 0 | 0 | _raw_spin_lock_irqsave 24%, pipe_poll 14%, __pollwait 9% |
| sng-lockofd | stress-ng | 23% | 23% | 0% | 23% | 23% | spinlock | 97% | 4.864e+06 | 1.164e+07 | 2.39 | 0.82 | 0.83 | 1.01 | 0 | 0 | 0 | 0 | posix_lock_inode 59%, native_queued_spin_lock_slowpath 19%, _raw_spin_lock 4% |
| sng-epoll | stress-ng | 23% | 22% | 1% | 17% | 17% | mutex/rwsem | 98% | 1.105e+06 | 1.133e+06 | 1.03 | - | - | - | - | - | - | - | osq_lock 10%, apparmor_sk_free_security 10%, apparmor_file_free_security 7% |
| sng-netlink-proc | stress-ng | 23% | 21% | 2% | 21% | 21% | mutex/rwsem | 99% | 5352 | 7128 | 1.33 | 1.06 | 0.95 | 0.89 | 1551748 | 0 | 0 | 0 | osq_lock 11%, netlink_broadcast_filtered 11%, folios_put_refs 6% |
| hb-pipe-threads | hackbench | 22% | 14% | 8% | 0% | 4% | spinlock | 0% | 5.556 | 1.449 | 0.26 | - | - | - | - | - | - | - | x64_sys_call 7%, 0x0000000000010e01 4%, perf_adjust_freq_unthr_context 3% |
| sng-resched | stress-ng | 21% | 14% | 7% | 18% | 18% | mutex/rwsem | 100% | 2.427e+07 | 1.022e+07 | 0.42 | - | - | - | - | - | - | - | osq_lock 7%, native_queued_spin_lock_slowpath 5%, anon_vma_interval_tree_insert 3% |
| sng-revio | stress-ng | 21% | 21% | 0% | 13% | 19% | spinlock | 66% | 5.981e+06 | 9.511e+06 | 1.59 | - | - | - | - | - | - | - | shmem_add_to_page_cache 34%, native_queued_spin_lock_slowpath 18%, __rcu_read_lock 9% |
| vms-mmap-pread-seq-mt | vm-scalability | 20% | 12% | 9% | 4% | 4% | spinlock | 98% | 2.129e+08 | 7.405e+08 | 3.48 | - | - | - | - | - | - | - | do_rw_once 33%, do_access 27%, next_uptodate_folio 16% |
| sng-sysfs | stress-ng | 20% | 12% | 8% | 9% | 10% | spinlock | 87% | 379.6 | 1465 | 3.86 | - | - | - | - | - | - | - | __refill_objects_node 4%, copy_page_range 4%, _raw_spin_lock 4% |
| sng-fork | stress-ng | 19% | 19% | 1% | 19% | 19% | mutex/rwsem | 99% | 3.335e+04 | 5.46e+04 | 1.64 | - | - | - | - | - | - | - | osq_lock 9%, folios_put_refs 8%, unmap_page_range 7% |
| sng-prctl | stress-ng | 19% | 19% | 0% | 18% | 19% | mutex/rwsem | 97% | 2.937e+04 | 5.497e+04 | 1.87 | - | - | - | - | - | - | - | osq_lock 9%, folios_put_refs 8%, unmap_page_range 6% |
| sng-numa | stress-ng | 19% | 14% | 5% | 12% | 16% | spinlock | 78% | 317.3 | 800.8 | 2.52 | - | - | - | - | - | - | - | __bitmap_weight 28%, native_queued_spin_lock_slowpath 13%, queue_folios_pte_range 11% |
| sng-loadavg | stress-ng | 18% | 9% | 9% | 0% | 0% | - | - | 5.89e+06 | 6.442e+06 | 1.09 | - | - | - | - | - | - | - |  |
| sng-tmpfs | stress-ng | 18% | 18% | 0% | 8% | 9% | spinlock | 87% | 127.3 | 1236 | 9.71 | - | - | - | - | - | - | - | native_queued_spin_lock_slowpath 9%, asm_exc_page_fault 8%, stress_mmap_check 6% |
| pbms-thread | perf bench sched | 18% | 18% | 0% | 0% | 5% | spinlock | 0% | 7.936 | 2.688 | 0.34 | - | - | - | - | - | - | - | __vm_munmap 7%, asm_sysvec_apic_timer_interrupt 5%, ktime_get 5% |
| hb-pipe-process | hackbench | 17% | 12% | 5% | 0% | 8% | spinlock | 0% | 5.882 | 1.506 | 0.26 | - | - | - | - | - | - | - | native_queued_spin_lock_slowpath 6%, hrtimer_interrupt 5%, update_sd_lb_stats.constprop.0 3% |
| sng-iomix | stress-ng | 17% | 9% | 8% | 1% | 1% | - | 74% | 1.859e+06 | 3.933e+06 | 2.12 | - | - | - | - | - | - | - | apparmor_capable 40%, entry_SYSCALL_64 8%, do_syscall_64 7% |
| sng-fd-race | stress-ng | 17% | 17% | 0% | 8% | 14% | spinlock | 58% | 8.942e+05 | 9.394e+05 | 1.05 | - | - | - | - | - | - | - | native_queued_spin_lock_slowpath 13%, entry_SYSCALL_64 12%, do_syscall_64 10% |
| sng-sockpair | stress-ng | 16% | 16% | 0% | 8% | 28% | spinlock | 28% | 1.181e+06 | 1.601e+06 | 1.36 | 1.01 | 0.94 | 0.93 | 819247 | 764 | 0 | 0 | native_queued_spin_lock_slowpath 25%, page_counter_uncharge 14%, apparmor_socket_post_create 4% |
| pbf-hash | perf bench futex | 16% | 16% | 0% | 10% | 10% | spinlock | 100% | 2.985e+06 | 2.312e+06 | 0.77 | - | - | - | - | - | - | - | futex_hash 26%, entry_SYSCALL_64 8%, do_syscall_64 8% |
| vms-anon-r-seq-mt | vm-scalability | 16% | 0% | 16% | 1% | 1% | - | 99% | 1.493e+08 | 2.658e+08 | 1.78 | - | - | - | - | - | - | - | do_access 37%, do_rw_once 26%, asm_exc_page_fault 17% |
| sng-metamix | stress-ng | 16% | 16% | 0% | 2% | 12% | spinlock | 15% | 1.629e+05 | 2.323e+05 | 1.43 | - | - | - | - | - | - | - | native_queued_spin_lock_slowpath 12%, stress_hash_jenkin 8%, entry_SYSCALL_64 8% |
| wisp-tlb_flush3 | will-it-scale, processes | 16% | 16% | 0% | 1% | 1% | - | 100% | 4.811e+06 | 1.852e+07 | 3.85 | - | - | - | - | - | - | - | next_uptodate_folio 12%, asm_exc_page_fault 11%, filemap_map_pages 8% |
| wisp-page_fault3 | will-it-scale, processes | 15% | 15% | 0% | 1% | 1% | - | 100% | 1.553e+07 | 5.891e+07 | 3.79 | - | - | - | - | - | - | - | asm_exc_page_fault 38%, sync_regs 13%, testcase 13% |
| sng-tlb-shootdown | stress-ng | 15% | 0% | 14% | 0% | 0% | - | 1% | 1.227e+05 | 1.552e+05 | 1.26 | - | - | - | - | - | - | - | stress_tlb_shootdown_child 76%, change_protection 8%, prot_commit_flush_ptes 2% |
| sng-chroot | stress-ng | 14% | 14% | 0% | 21% | 21% | mutex/rwsem | 99% | 3.161e+04 | 5.639e+04 | 1.78 | 0.94 | 0.97 | 1.03 | 1459172 | 0 | 0 | 0 | osq_lock 11%, folios_put_refs 7%, unmap_page_range 6% |
| hb-socket-process | hackbench | 14% | 13% | 0% | 0% | 3% | spinlock | 0% | 2.681 | 0.9355 | 0.35 | - | - | - | - | - | - | - | arch_cpu_idle 6%, 0x0000000000010e01 4%, psi_group_change 3% |
| hb-socket-threads | hackbench | 13% | 13% | 0% | 0% | 10% | spinlock | 0% | 2.463 | 0.8834 | 0.36 | - | - | - | - | - | - | - | tick_check_oneshot_broadcast_this_cpu 8%, _raw_spin_lock 8%, lapic_next_deadline 6% |
| sng-mmapaddr | stress-ng | 13% | 13% | 0% | 10% | 12% | spinlock | 80% | 6.539e+05 | 1.137e+06 | 1.74 | - | - | - | - | - | - | - | down_read 13%, _raw_spin_lock 9%, free_pgd_range 9% |
| wis-read4 | will-it-scale, threads | 13% | 13% | 0% | 6% | 6% | spinlock | 100% | 3.686e+07 | 9.844e+07 | 2.67 | - | - | - | - | - | - | - | filemap_get_entry 20%, _copy_to_iter 11%, shmem_file_read_iter 8% |
| sng-io-uring | stress-ng | 12% | 10% | 2% | 8% | 8% | spinlock | 99% | 1.559e+06 | 4.031e+06 | 2.58 | - | - | - | - | - | - | - | pvclock_clocksource_read_nowd 4%, __schedule 4%, native_queued_spin_lock_slowpath 3% |
| sng-close | stress-ng | 12% | 2% | 10% | 1% | 1% | - | 100% | 1.878e+05 | 3.136e+05 | 1.67 | - | - | - | - | - | - | - | do_dup2 26%, filp_flush 19%, fput_close 12% |
| sng-mmapfixed | stress-ng | 12% | 11% | 0% | 9% | 9% | spinlock | 95% | 6.438e+04 | 1.027e+05 | 1.59 | - | - | - | - | - | - | - | down_read 13%, free_pgd_range 12%, native_flush_tlb_one_user 9% |
| sng-inotify | stress-ng | 11% | 11% | 0% | 17% | 55% | spinlock | 31% | 55.41 | 199.2 | 3.59 | 1.08 | 1.08 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 51%, pv_native_safe_halt 3%, ktime_get 2% |
| sng-sysbadaddr | stress-ng | 10% | 10% | 1% | 6% | 11% | mutex/rwsem | 56% | 1.653e+04 | 5.618e+04 | 3.40 | - | - | - | - | - | - | - | unmap_page_range 5%, next_uptodate_folio 4%, folios_put_refs 4% |
| sng-itimer | stress-ng | 10% | 10% | 0% | 9% | 9% | spinlock | 100% | 1.6e+04 | 6.383e+04 | 3.99 | - | - | - | - | - | - | - | entry_SYSCALL_64 18%, do_syscall_64 15%, clear_bhb_loop 15% |
| sng-mmap | stress-ng | 10% | 10% | 0% | 7% | 25% | spinlock | 26% | 783.4 | 4591 | 5.86 | 1.01 | 1.01 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 23%, __refill_objects_node 4%, __mmap_region 3% |
| sng-sockabuse | stress-ng | 10% | 9% | 1% | 3% | 5% | spinlock | 67% | 918.4 | 3218 | 3.50 | - | - | - | - | - | - | - | entry_SYSCALL_64 3%, clear_bhb_loop 3%, do_syscall_64 3% |
| sng-pagemove | stress-ng | 10% | 10% | 0% | 2% | 2% | spinlock | 96% | 2.423e+04 | 3.526e+05 | 14.55 | - | - | - | - | - | - | - | native_flush_tlb_one_user 7%, mas_walk 5%, unmap_page_range 5% |
| sng-inode-flags | stress-ng | 10% | 9% | 1% | 4% | 9% | mutex/rwsem | 44% | 3.534e+05 | 8.089e+05 | 2.29 | - | - | - | - | - | - | - | apparmor_capable 18%, entry_SYSCALL_64 8%, do_syscall_64 8% |
| wisp-read4 | will-it-scale, processes | 9% | 9% | 0% | 5% | 5% | spinlock | 100% | 3.918e+07 | 1.039e+08 | 2.65 | - | - | - | - | - | - | - | filemap_get_entry 21%, _copy_to_iter 11%, shmem_file_read_iter 9% |
| wis-read2 | will-it-scale, threads | 9% | 9% | 0% | 5% | 5% | spinlock | 100% | 3.831e+07 | 1.125e+08 | 2.94 | - | - | - | - | - | - | - | filemap_get_entry 17%, _copy_to_iter 11%, shmem_file_read_iter 8% |
| sng-udp-flood | stress-ng | 9% | 9% | 0% | 3% | 3% | spinlock | 98% | 4.879e+06 | 1.399e+07 | 2.87 | - | - | - | - | - | - | - | icmp_out_count 12%, __ip_select_ident 11%, icmp_rcv 6% |
| sng-mprotect | stress-ng | 9% | 4% | 5% | 2% | 4% | spinlock | 52% | 1.228e+07 | 1.623e+07 | 1.32 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 8%, dec_rlimit_put_ucounts 8%, do_mprotect_pkey 5% |
| sng-dup | stress-ng | 8% | 8% | 0% | 3% | 3% | spinlock | 86% | 1.027e+04 | 2.762e+06 | 269.01 | - | - | - | - | - | - | - | entry_SYSCALL_64 8%, do_syscall_64 6%, clear_bhb_loop 6% |
| sng-prio-inv | stress-ng | 8% | 8% | 0% | 8% | 8% | spinlock | 100% | 3.89e+06 | 1.075e+07 | 2.76 | - | - | - | - | - | - | - | entry_SYSCALL_64 6%, pvclock_clocksource_read_nowd 6%, clear_bhb_loop 5% |
| wisp-read2 | will-it-scale, processes | 7% | 7% | 0% | 6% | 6% | spinlock | 100% | 3.553e+07 | 8.749e+07 | 2.46 | - | - | - | - | - | - | - | filemap_get_entry 20%, _copy_to_iter 16%, shmem_file_read_iter 8% |
| wisp-pipe1 | will-it-scale, processes | 7% | 7% | 0% | 7% | 7% | mutex/rwsem | 100% | 3.212e+07 | 1.237e+08 | 3.85 | - | - | - | - | - | - | - | entry_SYSCALL_64 14%, do_syscall_64 12%, clear_bhb_loop 11% |
| wisp-lock1 | will-it-scale, processes | 7% | 7% | 0% | 7% | 7% | spinlock | 100% | 4.754e+07 | 1.806e+08 | 3.80 | - | - | - | - | - | - | - | kmem_cache_alloc_noprof 11%, entry_SYSCALL_64 10%, do_syscall_64 9% |
| sng-eventfd | stress-ng | 7% | 6% | 0% | 6% | 6% | spinlock | 99% | 1.218e+06 | 3.257e+06 | 2.67 | - | - | - | - | - | - | - | pvclock_clocksource_read_nowd 3%, __schedule 3%, lockref_get_not_dead 3% |
| sng-kcmp | stress-ng | 7% | 7% | 0% | 7% | 7% | spinlock | 99% | 1.274e+06 | 4.778e+06 | 3.75 | - | - | - | - | - | - | - | entry_SYSCALL_64 10%, __do_sys_kcmp 10%, do_syscall_64 9% |
| sng-timerfd | stress-ng | 7% | 7% | 0% | 5% | 6% | spinlock | 99% | 3.583e+06 | 1.318e+07 | 3.68 | - | - | - | - | - | - | - | lapic_next_deadline 30%, asm_sysvec_apic_timer_interrupt 12%, _raw_spin_unlock_irq 6% |
| sng-sigxcpu | stress-ng | 6% | 6% | 0% | 7% | 7% | spinlock | 99% | 1.6e+04 | 6.239e+04 | 3.90 | - | - | - | - | - | - | - | entry_SYSCALL_64 12%, clear_bhb_loop 11%, do_syscall_64 10% |
| wis-pipe1 | will-it-scale, threads | 6% | 6% | 0% | 6% | 6% | mutex/rwsem | 100% | 2.994e+07 | 1.156e+08 | 3.86 | - | - | - | - | - | - | - | entry_SYSCALL_64 13%, do_syscall_64 11%, clear_bhb_loop 10% |
| wis-tlb_flush1 | will-it-scale, threads | 6% | 6% | 0% | 2% | 2% | spinlock | 100% | 7.244e+05 | 2.433e+05 | 0.34 | - | - | - | - | - | - | - | smp_call_function_many_cond 83%, llist_reverse_order 4%, native_queued_spin_lock_slowpath 2% |
| sng-fallocate | stress-ng | 6% | 6% | 0% | 2% | 5% | spinlock | 45% | 87.17 | 652.4 | 7.48 | - | - | - | - | - | - | - | shmem_add_to_page_cache 29%, shmem_get_folio_gfp 22%, folio_unlock 18% |
| sng-lease | stress-ng | 6% | 6% | 0% | 2% | 2% | spinlock | 95% | 1.214e+06 | 9.386e+05 | 0.77 | - | - | - | - | - | - | - | apparmor_file_alloc_security 40%, apparmor_file_free_security 40%, __d_lookup_rcu 1% |
| sng-sigio | stress-ng | 6% | 6% | 0% | 6% | 6% | spinlock | 96% | 1.793e+06 | 1.682e+07 | 9.38 | - | - | - | - | - | - | - | switch_mm_irqs_off 6%, pvclock_clocksource_read_nowd 5%, psi_group_change 3% |
| wis-sched_yield | will-it-scale, threads | 6% | 6% | 0% | 6% | 6% | spinlock | 100% | 5.031e+07 | 1.95e+08 | 3.88 | - | - | - | - | - | - | - | entry_SYSCALL_64 11%, do_syscall_64 9%, pvclock_clocksource_read_nowd 8% |
| sng-fifo | stress-ng | 6% | 6% | 0% | 4% | 4% | spinlock | 92% | 1.15e+07 | 1.586e+07 | 1.38 | - | - | - | - | - | - | - | pvclock_clocksource_read_nowd 6%, switch_mm_irqs_off 4%, psi_group_change 4% |
| wisp-sched_yield | will-it-scale, processes | 6% | 6% | 0% | 6% | 6% | spinlock | 100% | 5.032e+07 | 1.94e+08 | 3.85 | - | - | - | - | - | - | - | entry_SYSCALL_64 11%, do_syscall_64 9%, pvclock_clocksource_read_nowd 8% |
| sng-sock | stress-ng | 5% | 5% | 0% | 1% | 4% | spinlock | 39% | 2.61e+04 | 1.437e+04 | 0.55 | - | - | - | - | - | - | - | _copy_to_iter 44%, kernel_init_pages 17%, __tcp_select_window 5% |
| sng-alarm | stress-ng | 5% | 5% | 0% | 6% | 6% | spinlock | 99% | 4.828e+05 | 2.063e+06 | 4.27 | - | - | - | - | - | - | - | pvclock_clocksource_read_nowd 5%, pv_native_safe_halt 4%, __schedule 3% |
| sng-sigvtalrm | stress-ng | 5% | 5% | 0% | 5% | 5% | spinlock | 99% | 1.598e+04 | 6.385e+04 | 4.00 | - | - | - | - | - | - | - | entry_SYSCALL_64 20%, do_syscall_64 17%, clear_bhb_loop 16% |
| sng-schedmix | stress-ng | 5% | 2% | 3% | 2% | 2% | spinlock | 94% | 5.325e+04 | 4.581e+04 | 0.86 | - | - | - | - | - | - | - | stress_schedmix 7%, pvclock_clocksource_read_nowd 6%, lapic_next_deadline 6% |
| wisp-dup1 | will-it-scale, processes | 5% | 5% | 0% | 5% | 5% | spinlock | 100% | 4.568e+07 | 1.774e+08 | 3.88 | - | - | - | - | - | - | - | entry_SYSCALL_64 20%, do_syscall_64 17%, clear_bhb_loop 15% |
| wisp-unix1 | will-it-scale, processes | 5% | 5% | 0% | 5% | 5% | spinlock | 100% | 1.659e+07 | 6.335e+07 | 3.82 | - | - | - | - | - | - | - | entry_SYSCALL_64 7%, do_syscall_64 7%, clear_bhb_loop 6% |
| sng-nice | stress-ng | 5% | 5% | 0% | 5% | 5% | spinlock | 99% | 1933 | 7732 | 4.00 | - | - | - | - | - | - | - | entry_SYSCALL_64 9%, do_syscall_64 8%, clear_bhb_loop 8% |
| ub-pipe | UnixBench | 5% | 5% | 0% | 5% | 7% | mutex/rwsem | 76% | 3.064e+07 | 1.175e+08 | 3.84 | - | - | - | - | - | - | - | entry_SYSCALL_64 13%, do_syscall_64 12%, clear_bhb_loop 11% |
| vms-anon-w-rand | vm-scalability | 5% | 5% | 0% | 1% | 4% | spinlock | 26% | 1.874e+06 | 3.392e+06 | 1.81 | - | - | - | - | - | - | - | nrand48_r 56%, lrand48_r 19%, do_access 12% |
| sng-pkey | stress-ng | 5% | 5% | 0% | 3% | 3% | spinlock | 80% | 1.281e+06 | 4.205e+06 | 3.28 | - | - | - | - | - | - | - | change_protection 6%, native_flush_tlb_one_user 5%, clear_bhb_loop 4% |
| sng-sigurg | stress-ng | 5% | 5% | 0% | 5% | 5% | spinlock | 100% | 1.909e+06 | 2.121e+06 | 1.11 | - | - | - | - | - | - | - | entry_SYSCALL_64 10%, do_syscall_64 9%, clear_bhb_loop 8% |
| sng-poll | stress-ng | 5% | 5% | 0% | 5% | 6% | spinlock | 91% | 1.048e+06 | 4.268e+06 | 4.07 | - | - | - | - | - | - | - | entry_SYSCALL_64 7%, do_syscall_64 6%, clear_bhb_loop 6% |
| wis-lseek1 | will-it-scale, threads | 5% | 5% | 0% | 4% | 4% | mutex/rwsem | 100% | 8.521e+07 | 3.303e+08 | 3.88 | - | - | - | - | - | - | - | entry_SYSCALL_64 18%, do_syscall_64 16%, clear_bhb_loop 14% |
| wisp-eventfd1 | will-it-scale, processes | 5% | 5% | 0% | 5% | 5% | spinlock | 100% | 3.746e+07 | 1.441e+08 | 3.85 | - | - | - | - | - | - | - | entry_SYSCALL_64 16%, do_syscall_64 14%, clear_bhb_loop 12% |
| sng-pipe | stress-ng | 4% | 4% | 0% | 4% | 4% | spinlock | 100% | 1.302e+07 | 2.214e+07 | 1.70 | - | - | - | - | - | - | - | switch_mm_irqs_off 6%, pvclock_clocksource_read_nowd 5%, psi_group_change 3% |
| sng-vm-rw | stress-ng | 4% | 4% | 0% | 4% | 4% | spinlock | 99% | 1.109e+05 | 2.046e+06 | 18.45 | - | - | - | - | - | - | - | _copy_from_iter 24%, _copy_to_iter 24%, gup_put_folio 4% |
| wis-unix1 | will-it-scale, threads | 4% | 4% | 0% | 4% | 4% | spinlock | 100% | 1.555e+07 | 5.765e+07 | 3.71 | - | - | - | - | - | - | - | entry_SYSCALL_64 7%, do_syscall_64 6%, clear_bhb_loop 6% |
| wis-lseek2 | will-it-scale, threads | 4% | 4% | 0% | 4% | 4% | mutex/rwsem | 100% | 8.555e+07 | 3.299e+08 | 3.86 | - | - | - | - | - | - | - | entry_SYSCALL_64 18%, do_syscall_64 16%, clear_bhb_loop 14% |
| wis-futex4 | will-it-scale, threads | 4% | 4% | 0% | 5% | 5% | spinlock | 100% | 6.06e+07 | 2.337e+08 | 3.86 | - | - | - | - | - | - | - | entry_SYSCALL_64 13%, do_syscall_64 12%, clear_bhb_loop 10% |
| vms-anon-w-rand-mt | vm-scalability | 4% | 2% | 2% | 0% | 0% | - | 4% | 1.284e+06 | 3.038e+06 | 2.37 | - | - | - | - | - | - | - | nrand48_r 62%, lrand48_r 20%, do_access 10% |
| tlbflush | tlbflush | 4% | 4% | 0% | 0% | 0% | - | 3% | 7.447e+05 | 8.745e+05 | 1.17 | - | - | - | - | - | - | - | accessmm 83%, lapic_next_deadline 1%, asm_sysvec_call_function 1% |
| sng-switch | stress-ng | 4% | 4% | 0% | 4% | 4% | spinlock | 99% | 2.401e+06 | 1.944e+07 | 8.10 | - | - | - | - | - | - | - | switch_mm_irqs_off 6%, pvclock_clocksource_read_nowd 5%, psi_group_change 4% |
| wis-eventfd1 | will-it-scale, threads | 4% | 4% | 0% | 4% | 4% | spinlock | 100% | 3.407e+07 | 1.324e+08 | 3.89 | - | - | - | - | - | - | - | entry_SYSCALL_64 15%, do_syscall_64 13%, clear_bhb_loop 11% |
| sng-udp | stress-ng | 4% | 4% | 0% | 5% | 5% | spinlock | 89% | 7.169e+06 | 9.879e+06 | 1.38 | - | - | - | - | - | - | - | __ip_select_ident 5%, pvclock_clocksource_read_nowd 3%, switch_mm_irqs_off 3% |
| pbf-requeue | perf bench futex | 4% | 4% | 0% | 0% | 8% | spinlock | 0% | 86.96 | 33 | 0.38 | - | - | - | - | - | - | - | update_sd_lb_stats.constprop.0 12%, irqentry_enter 7%, pvclock_clocksource_read_nowd 7% |
| sng-vm-splice | stress-ng | 4% | 4% | 0% | 4% | 4% | mutex/rwsem | 99% | 1.318e+07 | 5.002e+07 | 3.80 | - | - | - | - | - | - | - | entry_SYSCALL_64 11%, do_syscall_64 10%, clear_bhb_loop 10% |
| sng-lockmix | stress-ng | 4% | 4% | 0% | 4% | 6% | spinlock | 66% | 2.99e+05 | 1.093e+06 | 3.65 | - | - | - | - | - | - | - | posix_lock_inode 74%, native_queued_spin_lock_slowpath 5%, entry_SYSCALL_64 2% |
| sng-tee | stress-ng | 4% | 4% | 0% | 3% | 4% | mutex/rwsem | 82% | 6.111e+05 | 5.723e+05 | 0.94 | - | - | - | - | - | - | - | entry_SYSCALL_64 14%, clear_bhb_loop 12%, do_syscall_64 12% |
| sng-timer | stress-ng | 4% | 4% | 0% | 4% | 4% | spinlock | 99% | 2.812e+06 | 1.052e+07 | 3.74 | - | - | - | - | - | - | - | lapic_next_deadline 20%, asm_sysvec_apic_timer_interrupt 8%, _raw_spin_unlock_irq 4% |
| wisp-futex4 | will-it-scale, processes | 4% | 4% | 0% | 4% | 4% | spinlock | 100% | 6.374e+07 | 2.459e+08 | 3.86 | - | - | - | - | - | - | - | entry_SYSCALL_64 14%, do_syscall_64 12%, clear_bhb_loop 11% |
| sng-sleep | stress-ng | 4% | 3% | 1% | 2% | 4% | spinlock | 64% | 1.761e+05 | 6.285e+05 | 3.57 | - | - | - | - | - | - | - | stress_atomic_lock_acquire_relax 6%, switch_mm_irqs_off 4%, pvclock_clocksource_read_nowd 4% |
| sng-timermix | stress-ng | 4% | 4% | 0% | 4% | 4% | spinlock | 99% | 2.82e+06 | 1.058e+07 | 3.75 | - | - | - | - | - | - | - | lapic_next_deadline 19%, asm_sysvec_apic_timer_interrupt 7%, copy_fpstate_to_sigframe 5% |
| sng-enosys | stress-ng | 4% | 4% | 0% | 2% | 2% | spinlock | 88% | 8.294e+05 | 3.585e+06 | 4.32 | - | - | - | - | - | - | - | entry_SYSCALL_64 4%, pvclock_clocksource_read_nowd 4%, do_syscall_64 4% |
| wisp-context_switch1 | will-it-scale, processes | 4% | 4% | 0% | 4% | 4% | spinlock | 100% | 9.216e+06 | 3.524e+07 | 3.82 | - | - | - | - | - | - | - | switch_mm_irqs_off 5%, pvclock_clocksource_read_nowd 5%, clear_bhb_loop 4% |
| sng-splice | stress-ng | 3% | 3% | 0% | 3% | 3% | mutex/rwsem | 99% | 5.547e+06 | 2.109e+07 | 3.80 | - | - | - | - | - | - | - | entry_SYSCALL_64 15%, do_syscall_64 13%, clear_bhb_loop 13% |
| pbf-wake | perf bench futex | 3% | 3% | 0% | 0% | 8% | spinlock | 0% | 34.48 | 9.756 | 0.28 | - | - | - | - | - | - | - | _raw_spin_unlock_irq 6%, folios_put_refs 5%, set_root 5% |
| sng-vm | stress-ng | 3% | 3% | 0% | 1% | 1% | spinlock | 89% | 7.25e+05 | 1.771e+06 | 2.44 | - | - | - | - | - | - | - | stress_vm_rowhammer.arch_sapphirerapids 36%, stress_vm_walking_flush_data.arch_sapphirerapids 20%, stress_vm_write64ds 8% |
| sng-bad-altstack | stress-ng | 3% | 3% | 0% | 5% | 6% | spinlock | 84% | 1.098e+04 | 3.074e+04 | 2.80 | - | - | - | - | - | - | - | data_push_tail 24%, data_alloc 14%, prb_reserve 4% |
| sng-sigfd | stress-ng | 3% | 3% | 0% | 2% | 2% | spinlock | 91% | 6.346e+06 | 7.5e+06 | 1.18 | - | - | - | - | - | - | - | apparmor_task_kill 37%, inc_rlimit_get_ucounts 10%, dec_rlimit_put_ucounts 9% |
| sng-sigabrt | stress-ng | 3% | 3% | 0% | 4% | 5% | spinlock | 88% | 1.13e+04 | 3.046e+04 | 2.70 | - | - | - | - | - | - | - | data_push_tail 26%, data_alloc 15%, prb_reserve 5% |
| sng-vm-segv | stress-ng | 3% | 3% | 0% | 3% | 3% | spinlock | 91% | 1.097e+04 | 3.114e+04 | 2.84 | - | - | - | - | - | - | - | data_push_tail 26%, data_alloc 16%, prb_reserve 3% |
| sng-sem | stress-ng | 3% | 3% | 0% | 3% | 3% | spinlock | 100% | 5.154e+07 | 8.196e+07 | 1.59 | - | - | - | - | - | - | - | pvclock_clocksource_read_nowd 7%, restore_fpregs_from_fpstate 5%, save_fpregs_to_fpstate 5% |
| sng-icmp-flood | stress-ng | 3% | 3% | 0% | 3% | 3% | spinlock | 98% | 9.76e+06 | 1.769e+07 | 1.81 | - | - | - | - | - | - | - | icmp_out_count 52%, raw_sendmsg 2%, __refill_objects_node 2% |
| wis-readseek1 | will-it-scale, threads | 3% | 3% | 0% | 3% | 3% | mutex/rwsem | 100% | 2.862e+07 | 1.1e+08 | 3.84 | - | - | - | - | - | - | - | entry_SYSCALL_64 12%, do_syscall_64 11%, _copy_to_iter 11% |
| wis-futex2 | will-it-scale, threads | 3% | 3% | 0% | 3% | 3% | spinlock | 100% | 5.244e+07 | 2.018e+08 | 3.85 | - | - | - | - | - | - | - | gup_fast_fallback 13%, entry_SYSCALL_64 11%, do_syscall_64 10% |
| wis-writeseek1 | will-it-scale, threads | 3% | 3% | 0% | 3% | 3% | mutex/rwsem | 100% | 2.753e+07 | 1.057e+08 | 3.84 | - | - | - | - | - | - | - | entry_SYSCALL_64 12%, copy_folio_from_iter_atomic 11%, do_syscall_64 10% |
| wis-readseek3 | will-it-scale, threads | 3% | 3% | 0% | 3% | 3% | mutex/rwsem | 100% | 2.831e+07 | 1.094e+08 | 3.87 | - | - | - | - | - | - | - | entry_SYSCALL_64 12%, _copy_to_iter 11%, do_syscall_64 11% |
| wisp-futex2 | will-it-scale, processes | 3% | 3% | 0% | 3% | 3% | spinlock | 100% | 5.257e+07 | 2.03e+08 | 3.86 | - | - | - | - | - | - | - | gup_fast_fallback 12%, entry_SYSCALL_64 11%, do_syscall_64 10% |
| ub-context1 | UnixBench | 3% | 3% | 0% | 3% | 4% | spinlock | 75% | 1.639e+06 | 1.581e+07 | 9.65 | - | - | - | - | - | - | - | switch_mm_irqs_off 5%, pvclock_clocksource_read_nowd 5%, do_syscall_64 4% |
| sng-pseek | stress-ng | 3% | 3% | 0% | 2% | 2% | mutex/rwsem | 99% | 2.897e+06 | 3.474e+06 | 1.20 | - | - | - | - | - | - | - | stress_peekio_exercise 21%, pseek_fill_buf.arch_sapphirerapids 5%, entry_SYSCALL_64 4% |
| sng-dentrycache | stress-ng | 3% | 3% | 0% | 1% | 1% | spinlock | 91% | 5.229e+06 | 5.461e+06 | 1.04 | - | - | - | - | - | - | - | lockref_get_not_dead 46%, lockref_put_return 40%, __d_lookup_rcu 2% |
| wis-context_switch1 | will-it-scale, threads | 2% | 2% | 0% | 2% | 2% | spinlock | 100% | 9.646e+06 | 1.789e+07 | 1.85 | - | - | - | - | - | - | - | __switch_to 51%, pvclock_clocksource_read_nowd 2%, entry_SYSCALL_64 2% |
| sng-sem-sysv | stress-ng | 2% | 2% | 0% | 2% | 3% | spinlock | 54% | 8.322e+04 | 6.506e+04 | 0.78 | - | - | - | - | - | - | - | lapic_next_deadline 6%, pv_native_safe_halt 6%, pvclock_clocksource_read_nowd 4% |
| wis-read1 | will-it-scale, threads | 2% | 2% | 0% | 2% | 2% | mutex/rwsem | 100% | 4.304e+07 | 1.628e+08 | 3.78 | - | - | - | - | - | - | - | _copy_to_iter 16%, entry_SYSCALL_64 9%, do_syscall_64 8% |
| pbf-hash-shared | perf bench futex | 2% | 2% | 0% | 2% | 2% | spinlock | 100% | 2.786e+06 | 2.173e+06 | 0.78 | - | - | - | - | - | - | - | futex_hash 18%, gup_fast_fallback 10%, futex_q_lock 8% |
| wis-read3 | will-it-scale, threads | 2% | 2% | 0% | 2% | 2% | mutex/rwsem | 100% | 4.267e+07 | 1.625e+08 | 3.81 | - | - | - | - | - | - | - | _copy_to_iter 16%, entry_SYSCALL_64 9%, do_syscall_64 8% |
| sng-nanosleep | stress-ng | 2% | 2% | 0% | 2% | 2% | spinlock | 99% | 1.133e+05 | 3.984e+05 | 3.52 | - | - | - | - | - | - | - | pvclock_clocksource_read_nowd 5%, __schedule 4%, select_task_rq_fair 4% |
| sng-hdd | stress-ng | 2% | 2% | 0% | 1% | 2% | spinlock | 68% | 3.163e+05 | 5.498e+05 | 1.74 | - | - | - | - | - | - | - | _copy_to_iter 26%, shmem_add_to_page_cache 22%, stress_hdd 21% |
| wis-write1 | will-it-scale, threads | 2% | 2% | 0% | 2% | 2% | mutex/rwsem | 100% | 3.657e+07 | 1.374e+08 | 3.76 | - | - | - | - | - | - | - | copy_folio_from_iter_atomic 15%, folio_unlock 11%, entry_SYSCALL_64 8% |
| wis-tlb_flush3 | will-it-scale, threads | 2% | 1% | 1% | 1% | 1% | - | 100% | 7.983e+05 | 2.286e+05 | 0.29 | - | - | - | - | - | - | - | smp_call_function_many_cond 86%, llist_reverse_order 3%, __flush_smp_call_function_queue 2% |
| sng-mq | stress-ng | 2% | 2% | 0% | 1% | 1% | spinlock | 98% | 8.5e+06 | 1.114e+07 | 1.31 | - | - | - | - | - | - | - | fdget 18%, fput 9%, entry_SYSCALL_64 4% |
| sng-min-nanosleep | stress-ng | 2% | 2% | 0% | 2% | 2% | spinlock | 81% | 458.6 | 1815 | 3.96 | - | - | - | - | - | - | - | lapic_next_deadline 13%, pv_native_safe_halt 8%, pvclock_clocksource_read_nowd 7% |
| sng-sigrt | stress-ng | 2% | 1% | 0% | 1% | 1% | spinlock | 85% | 3.821e+06 | 4.374e+06 | 1.14 | - | - | - | - | - | - | - | apparmor_task_kill 25%, dec_rlimit_put_ucounts 12%, inc_rlimit_get_ucounts 12% |
| ub-syscall | UnixBench | 2% | 2% | 0% | 2% | 2% | spinlock | 76% | 2.034e+07 | 7.836e+07 | 3.85 | - | - | - | - | - | - | - | entry_SYSCALL_64 22%, do_syscall_64 19%, clear_bhb_loop 18% |
| pbf-wakepar | perf bench futex | 2% | 2% | 0% | 0% | 1% | spinlock | 0% | 277.8 | 250 | 0.90 | - | - | - | - | - | - | - | update_se 6%, lapic_next_deadline 6%, update_sd_lb_stats.constprop.0 4% |
| sng-msyncmany | stress-ng | 2% | 2% | 0% | 0% | 1% | spinlock | 39% | 7.361e+04 | 2.791e+05 | 3.79 | - | - | - | - | - | - | - | stress_msyncmany_child 89%, native_queued_spin_lock_slowpath 1%, mas_walk 1% |
| sng-cap | stress-ng | 2% | 0% | 1% | - | - | spinlock | 0% | - | - | - | - | - | - | - | - | - | - | free_pcppages_bulk 8%, irqentry_enter 5%, clockevents_program_event 5% |
| sng-sigq | stress-ng | 2% | 2% | 0% | 1% | 1% | spinlock | 98% | 6.792e+06 | 8.748e+06 | 1.29 | - | - | - | - | - | - | - | apparmor_task_kill 35%, inc_rlimit_get_ucounts 4%, dec_rlimit_put_ucounts 4% |
| sng-sigsuspend | stress-ng | 2% | 2% | 0% | 2% | 2% | spinlock | 100% | 4.341e+06 | 6.653e+06 | 1.53 | - | - | - | - | - | - | - | apparmor_task_kill 28%, stress_lock_acquire 4%, switch_mm_irqs_off 3% |
| sng-get | stress-ng | 1% | 1% | 0% | 1% | 3% | spinlock | 45% | 1.38e+06 | 1.335e+06 | 0.97 | - | - | - | - | - | - | - | __do_sys_getpriority 11%, do_syscall_64 3%, entry_SYSCALL_64 3% |
| sng-sigill | stress-ng | 1% | 1% | 0% | 1% | 1% | spinlock | 99% | 3.871e+06 | 8.719e+06 | 2.25 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 26%, dec_rlimit_put_ucounts 24%, asm_exc_invalid_op 11% |
| sng-sigpending | stress-ng | 1% | 1% | 0% | 1% | 1% | spinlock | 98% | 4.882e+06 | 8.627e+06 | 1.77 | - | - | - | - | - | - | - | apparmor_task_kill 23%, inc_rlimit_get_ucounts 16%, dec_rlimit_put_ucounts 16% |
| sng-userfaultfd | stress-ng | 1% | 1% | 0% | 1% | 1% | spinlock | 90% | 1.061e+06 | 1.993e+06 | 1.88 | - | - | - | - | - | - | - | stress_atomic_lock_acquire_relax 70%, asm_exc_page_fault 1%, page_counter_uncharge 1% |
| sng-vm-addr | stress-ng | 1% | 1% | 0% | 0% | 0% | - | 89% | 233.9 | 198 | 0.85 | - | - | - | - | - | - | - | stress_vm_addr_revinv.arch_sapphirerapids 54%, stress_vm_addr_rev.arch_sapphirerapids 43%, _raw_spin_lock 0% |
| sng-remap | stress-ng | 1% | 1% | 0% | 0% | 0% | - | 97% | 1521 | 5257 | 3.46 | - | - | - | - | - | - | - | vma_interval_tree_insert 6%, __get_user_pages 3%, native_flush_tlb_one_user 3% |
| sng-sigsegv | stress-ng | 1% | 1% | 0% | 1% | 1% | spinlock | 98% | 6.033e+06 | 8.824e+06 | 1.46 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 31%, dec_rlimit_put_ucounts 29%, entry_SYSCALL_64 3% |
| sng-ping-sock | stress-ng | 1% | 1% | 0% | 1% | 1% | spinlock | 99% | 5.767e+06 | 9.117e+06 | 1.58 | - | - | - | - | - | - | - | __ip_select_ident 45%, icmp_out_count 12%, icmp_rcv 5% |
| wis-tlb_flush2 | will-it-scale, threads | 1% | 0% | 1% | 0% | 0% | - | 100% | 1.228e+06 | 4.297e+05 | 0.35 | - | - | - | - | - | - | - | smp_call_function_many_cond 85%, llist_reverse_order 3%, __flush_smp_call_function_queue 1% |
| sng-signal | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 100% | 5.764e+06 | 8.675e+06 | 1.51 | - | - | - | - | - | - | - | apparmor_task_kill 29%, inc_rlimit_get_ucounts 19%, dec_rlimit_put_ucounts 19% |
| sng-stackmmap | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 98% | 5845 | 2.188e+04 | 3.74 | - | - | - | - | - | - | - | stress_stackmmap_push_msync 79%, asm_exc_page_fault 1%, unmap_page_range 1% |
| pbf-lock-pi | perf bench futex | 1% | 1% | 0% | 1% | 6% | spinlock | 19% | 936 | 204 | 0.22 | - | - | - | - | - | - | - | lapic_next_deadline 9%, pv_native_safe_halt 6%, pvclock_clocksource_read_nowd 5% |
| sng-stack | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 99% | 5.704e+06 | 8.518e+06 | 1.49 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 32%, dec_rlimit_put_ucounts 29%, asm_exc_page_fault 6% |
| sng-sigpipe | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 98% | 7.497e+06 | 8.826e+06 | 1.18 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 39%, dec_rlimit_put_ucounts 38%, __fpu_restore_sig 2% |
| sng-sigxfsz | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 99% | 7.177e+06 | 8.813e+06 | 1.23 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 36%, dec_rlimit_put_ucounts 35%, __fpu_restore_sig 2% |
| wisp-signal1 | will-it-scale, processes | 1% | 1% | 0% | 1% | 1% | - | 100% | 7.945e+06 | 8.759e+06 | 1.10 | - | - | - | - | - | - | - | apparmor_task_kill 33%, inc_rlimit_get_ucounts 21%, dec_rlimit_put_ucounts 20% |
| sng-sigtrap | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 99% | 6.785e+06 | 8.821e+06 | 1.30 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 36%, dec_rlimit_put_ucounts 34%, __fpu_restore_sig 2% |
| sng-sigbus | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 98% | 6.845e+06 | 8.813e+06 | 1.29 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 37%, dec_rlimit_put_ucounts 35%, asm_exc_page_fault 4% |
| sng-sigfpe | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 98% | 5.427e+06 | 8.813e+06 | 1.62 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 27%, dec_rlimit_put_ucounts 26%, entry_SYSCALL_64 4% |
| sng-mlockmany | stress-ng | 1% | 0% | 0% | - | - | spinlock | 0% | - | - | - | - | - | - | - | - | - | - | update_sd_lb_stats.constprop.0 10%, pvclock_clocksource_read_nowd 6%, sched_balance_trigger 5% |
| sng-mmaprandom | stress-ng | 1% | 1% | 0% | - | - | spinlock | 0% | - | - | - | - | - | - | - | - | - | - | update_sd_lb_stats.constprop.0 7%, _raw_spin_lock 5%, perf_cpu_map__idx 5% |
| sng-signest | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 98% | 6.307e+06 | 8.667e+06 | 1.37 | - | - | - | - | - | - | - | apparmor_task_kill 28%, inc_rlimit_get_ucounts 21%, dec_rlimit_put_ucounts 20% |
| sng-mincore | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 100% | 3.021e+04 | 1.15e+05 | 3.81 | - | - | - | - | - | - | - | asm_exc_page_fault 13%, entry_SYSCALL_64 7%, mt_find 6% |
| sng-lockf | stress-ng | 1% | 1% | 0% | 1% | 1% | - | 99% | 6.049e+05 | 2.054e+06 | 3.40 | - | - | - | - | - | - | - | posix_lock_inode 95%, do_syscall_64 1%, entry_SYSCALL_64 0% |
| sng-key | stress-ng | 1% | 1% | 0% | - | - | spinlock | 0% | - | - | - | - | - | - | - | - | - | - | x86_pmu_disable 6%, pv_native_safe_halt 4%, asm_sysvec_apic_timer_interrupt 4% |
| sng-usersyscall | stress-ng | 1% | 1% | 0% | 0% | 0% | - | 99% | 3.384e+06 | 4.403e+06 | 1.30 | - | - | - | - | - | - | - | inc_rlimit_get_ucounts 34%, dec_rlimit_put_ucounts 33%, entry_SYSCALL_64 3% |
| sng-urandom | stress-ng | 1% | 1% | 0% | 0% | 0% | - | 98% | 4.628e+05 | 1.728e+06 | 3.73 | - | - | - | - | - | - | - | chacha_permute 45%, _copy_to_iter 10%, chacha_block_generic 10% |
| sng-syscall | stress-ng | 1% | 0% | 0% | 0% | 0% | - | 2% | 1324 | 5257 | 3.97 | - | - | - | - | - | - | - | 0x000000000002c9b5 5%, _PyEval_EvalFrameDefault 5%, 0x000000000002c9a5 4% |
| vms-anon-cow-rand-mt | vm-scalability | 1% | 1% | 0% | 1% | 1% | spinlock | 100% | 3.031e+06 | 9.989e+06 | 3.30 | - | - | - | - | - | - | - | smp_call_function_many_cond 77%, llist_reverse_order 4%, copy_mc_enhanced_fast_string 3% |
| sng-aiol | stress-ng | 0% | 0% | 0% | - | - | spinlock | 0% | - | - | - | - | - | - | - | - | - | - | idle_cpu 9%, tick_check_oneshot_broadcast_this_cpu 7%, psi_group_change 5% |
| sng-mcontend | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 65% | 3138 | 1.794e+04 | 5.71 | - | - | - | - | - | - | - | stress_memory_contend.isra.0 97%, shim_clflush_op 2%, update_cfs_group 0% |
| vms-anon-rx-rand-mt | vm-scalability | 0% | 0% | 0% | 0% | 0% | - | 98% | 8.771e+07 | 9.324e+07 | 1.06 | - | - | - | - | - | - | - | do_access 91%, do_rw_once 3%, nrand48_r 2% |
| sng-syncload | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 67% | 85.59 | 342.5 | 4.00 | - | - | - | - | - | - | - | 0x000000000000087b 27%, stress_time_now_timespec 7%, stress_syncload_pause 7% |
| wisp-open2 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 1.016e+07 | 8.949e+06 | 0.88 | - | - | - | - | - | - | - | apparmor_file_free_security 43%, apparmor_file_alloc_security 43%, entry_SYSCALL_64 1% |
| wisp-open1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 1.018e+07 | 8.954e+06 | 0.88 | - | - | - | - | - | - | - | apparmor_file_alloc_security 43%, apparmor_file_free_security 43%, entry_SYSCALL_64 1% |
| wisp-poll2 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 1.696e+07 | 6.52e+07 | 3.84 | - | - | - | - | - | - | - | do_sys_poll 39%, fdget 21%, testcase 9% |
| wis-poll2 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 100% | 5.053e+06 | 1.941e+07 | 3.84 | - | - | - | - | - | - | - | fdget 37%, fput 34%, do_sys_poll 10% |
| ub-fstime | UnixBench | 0% | 0% | 0% | 0% | 23% | spinlock | 1% | 1.872e+07 | 3.988e+07 | 2.13 | 1.07 | 1.09 | 1.02 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 21%, copy_page_range 3%, asm_exc_page_fault 3% |
| sng-mtx | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 102% | 2.144e+08 | 2.796e+09 | 13.04 | - | - | - | - | - | - | - | pthread_mutex_unlock 44%, pthread_mutex_lock 39%, mtx_exercise 6% |
| sng-aio | stress-ng | 0% | 0% | 0% | - | - | spinlock | 0% | - | - | - | - | - | - | - | - | - | - | folios_put_refs 13%, xas_load 9%, _raw_spin_lock 7% |
| sng-futex | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 87% | 1.417e+06 | 1.175e+06 | 0.83 | - | - | - | - | - | - | - | get_futex_key 29%, try_get_folio 23%, try_grab_folio_fast 21% |
| sng-fiemap | stress-ng | 0% | 0% | 0% | - | - | spinlock | 0% | - | - | - | - | - | - | - | - | - | - | pick_task_fair 7%, rb_erase 5%, update_sd_lb_stats.constprop.0 5% |
| sng-acl | stress-ng | 0% | 0% | 0% | - | - | spinlock | 0% | - | - | - | - | - | - | - | - | - | - | pvclock_clocksource_read_nowd 10%, asm_sysvec_apic_timer_interrupt 6%, _raw_spin_lock_irqsave 5% |
| sng-access | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 98% | 1.701e+05 | 4.935e+05 | 2.90 | - | - | - | - | - | - | - | __d_lookup_rcu 10%, entry_SYSCALL_64 7%, clear_bhb_loop 6% |
| wisp-read1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 4.253e+07 | 1.614e+08 | 3.79 | - | - | - | - | - | - | - | _copy_to_iter 25%, entry_SYSCALL_64 9%, do_syscall_64 8% |
| vms-lru-shm-rand | vm-scalability | 0% | 0% | 0% | 0% | 7% | spinlock | 1% | 2.919e+06 | 6.379e+06 | 2.19 | - | - | - | - | - | - | - | __free_one_page 13%, find_lock_entries 12%, lru_gen_del_folio.constprop.0 9% |
| sng-malloc | stress-ng | 0% | 0% | 0% | 1% | 1% | - | 87% | 1.919e+07 | 6.408e+07 | 3.34 | - | - | - | - | - | - | - | stress_atomic_lock_acquire 52%, stress_lock_acquire 35%, stress_lock_release 3% |
| sng-seek | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 92% | 1.632e+05 | 6.293e+05 | 3.86 | - | - | - | - | - | - | - | mapping_seek_hole_data 74%, xas_find 13%, xas_move_index 4% |
| vms-anon-wx-rand-mt | vm-scalability | 0% | 0% | 0% | 0% | 7% | spinlock | 0% | 1.674e+06 | 9.407e+06 | 5.62 | - | - | - | - | - | - | - | 0x00000000000b24dc 7%, 0x0000000000010e05 5%, kfree 4% |
| sng-statmount | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 91% | 6.239e+04 | 6.934e+04 | 1.11 | - | - | - | - | - | - | - | lockref_get 42%, lockref_put_return 42%, down_read 2% |
| wisp-open3 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 3.821e+06 | 2.73e+06 | 0.71 | - | - | - | - | - | - | - | lockref_put_return 47%, lockref_get 22%, lockref_get_not_dead 21% |
| vms-msync-mt | vm-scalability | 0% | 0% | 0% | 0% | 0% | - | 95% | 7.913e+06 | 2.76e+07 | 3.49 | - | - | - | - | - | - | - | do_rw_once 83%, do_access 15%, asm_sysvec_call_function 0% |
| wisp-read3 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 4.681e+07 | 1.771e+08 | 3.78 | - | - | - | - | - | - | - | _copy_to_iter 18%, entry_SYSCALL_64 10%, do_syscall_64 9% |
| sng-kill | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 55% | 1.07e+04 | 9561 | 0.89 | - | - | - | - | - | - | - | apparmor_task_kill 97%, get_task_cred 0%, apparmor_capable 0% |
| ebizzy | ebizzy | 0% | 0% | 0% | 0% | 0% | - | 89% | 1.117e+06 | 4.247e+06 | 3.80 | - | - | - | - | - | - | - | 0x00000000001b0dd2 98%, 0x00000000001b0dd4 0%, compare 0% |
| wisp-write1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 3.963e+07 | 1.484e+08 | 3.75 | - | - | - | - | - | - | - | copy_folio_from_iter_atomic 16%, folio_unlock 12%, entry_SYSCALL_64 8% |
| sng-sendfile | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 100% | 2.549e+05 | 8.673e+05 | 3.40 | - | - | - | - | - | - | - | shmem_get_folio_gfp 34%, filemap_get_entry 26%, folio_unlock 10% |
| sng-rmap | stress-ng | 0% | 0% | 0% | 0% | 7% | spinlock | 0% | 8.88e+04 | 2.308e+05 | 2.60 | - | - | - | - | - | - | - | idle_cpu 10%, _nohz_idle_balance.isra.0 9%, update_sd_lb_stats.constprop.0 5% |
| sng-rseq | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 86% | 4730 | 1.801e+04 | 3.81 | - | - | - | - | - | - | - | rseq_test 99%, asm_sysvec_apic_timer_interrupt 0%, lapic_next_deadline 0% |
| wisp-getppid1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 1.055e+08 | 4.072e+08 | 3.86 | - | - | - | - | - | - | - | entry_SYSCALL_64 23%, do_syscall_64 20%, clear_bhb_loop 19% |
| wisp-lseek2 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 1.021e+08 | 3.956e+08 | 3.87 | - | - | - | - | - | - | - | entry_SYSCALL_64 23%, do_syscall_64 20%, clear_bhb_loop 17% |
| sng-zero | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 99% | 6.594e+07 | 2.507e+08 | 3.80 | - | - | - | - | - | - | - | read_zero 20%, entry_SYSCALL_64 14%, do_syscall_64 12% |
| sng-readahead | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 99% | 1.675e+07 | 6.889e+07 | 4.11 | - | - | - | - | - | - | - | stress_readahead 25%, entry_SYSCALL_64 12%, do_syscall_64 10% |
| wis-malloc2 | will-it-scale, threads | 0% | 0% | 0% | - | - | - | 102% | - | - | - | - | - | - | - | - | - | - | testcase 100%, get_jiffies_update 0%, lapic_next_deadline 0% |
| wis-pthread_mutex2 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 102% | 8.517e+08 | 3.265e+09 | 3.83 | - | - | - | - | - | - | - | pthread_mutex_lock 46%, pthread_mutex_unlock 44%, testcase 5% |
| wisp-pthread_mutex1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 102% | 2.368e+09 | 9.154e+09 | 3.87 | - | - | - | - | - | - | - | pthread_mutex_lock 38%, pthread_mutex_unlock 31%, testcase 19% |
| wis-getppid1 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 100% | 1.053e+08 | 4.069e+08 | 3.86 | - | - | - | - | - | - | - | entry_SYSCALL_64 23%, do_syscall_64 20%, clear_bhb_loop 19% |
| sng-personality | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 99% | 1.455e+06 | 5.535e+06 | 3.80 | - | - | - | - | - | - | - | entry_SYSCALL_64 25%, do_syscall_64 22%, clear_bhb_loop 19% |
| wis-poll1 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 100% | 6.095e+07 | 2.348e+08 | 3.85 | - | - | - | - | - | - | - | do_sys_poll 22%, entry_SYSCALL_64 13%, do_syscall_64 12% |
| wis-futex3 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 100% | 9.077e+07 | 3.497e+08 | 3.85 | - | - | - | - | - | - | - | entry_SYSCALL_64 19%, do_syscall_64 17%, clear_bhb_loop 14% |
| wis-pread3 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 100% | 4.682e+07 | 1.763e+08 | 3.77 | - | - | - | - | - | - | - | _copy_to_iter 18%, entry_SYSCALL_64 10%, do_syscall_64 9% |
| wisp-malloc1 | will-it-scale, processes | 0% | 0% | 0% | - | - | - | 102% | - | - | - | - | - | - | - | - | - | - | testcase 100%, get_jiffies_update 0%, asm_sysvec_apic_timer_interrupt 0% |
| wisp-malloc2 | will-it-scale, processes | 0% | 0% | 0% | - | - | - | 102% | - | - | - | - | - | - | - | - | - | - | testcase 100%, asm_sysvec_apic_timer_interrupt 0%, ktime_get_update_offsets_now 0% |
| wisp-lseek1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 1.025e+08 | 3.966e+08 | 3.87 | - | - | - | - | - | - | - | entry_SYSCALL_64 22%, do_syscall_64 20%, clear_bhb_loop 18% |
| wisp-pread3 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 5.135e+07 | 1.899e+08 | 3.70 | - | - | - | - | - | - | - | _copy_to_iter 16%, entry_SYSCALL_64 11%, do_syscall_64 9% |
| wisp-posix_semaphore1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 102% | 6.694e+08 | 2.566e+09 | 3.83 | - | - | - | - | - | - | - | sem_post 47%, sem_wait 44%, testcase 4% |
| sng-context | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 100% | 5.855e+04 | 2.244e+05 | 3.83 | - | - | - | - | - | - | - | swapcontext 38%, entry_SYSCALL_64 13%, do_syscall_64 11% |
| sng-waitcpu | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 90% | 1012 | 3937 | 3.89 | - | - | - | - | - | - | - | stress_waitcpu_x86_tpause0 50%, stress_waitcpu_x86_tpause1 49%, stress_waitcpu_x86_umwait0 0% |
| sng-x86syscall | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 99% | 9.909e+07 | 3.789e+08 | 3.82 | - | - | - | - | - | - | - | entry_SYSCALL_64 22%, do_syscall_64 19%, clear_bhb_loop 17% |
| wis-pread1 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 100% | 4.729e+07 | 1.808e+08 | 3.82 | - | - | - | - | - | - | - | _copy_to_iter 18%, entry_SYSCALL_64 10%, do_syscall_64 9% |
| wisp-futex3 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 8.859e+07 | 3.423e+08 | 3.86 | - | - | - | - | - | - | - | entry_SYSCALL_64 19%, do_syscall_64 17%, clear_bhb_loop 14% |
| wisp-pthread_mutex5 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 102% | 2.376e+09 | 9.262e+09 | 3.90 | - | - | - | - | - | - | - | pthread_mutex_lock 34%, testcase 31%, pthread_mutex_unlock 24% |
| wisp-pthread_mutex4 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 102% | 2.262e+09 | 8.783e+09 | 3.88 | - | - | - | - | - | - | - | pthread_mutex_lock 45%, pthread_mutex_unlock 24%, testcase 19% |
| sng-utime | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 99% | 2.734e+05 | 9.679e+05 | 3.54 | - | - | - | - | - | - | - | ktime_get_coarse_real_ts64_mg 8%, __d_lookup_rcu 7%, _copy_from_user 6% |
| sng-getrandom | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 100% | 9.526e+05 | 3.607e+06 | 3.79 | - | - | - | - | - | - | - | 0x0000000000001708 5%, 0x00000000000016ba 5%, 0x0000000000001691 5% |
| wisp-pread1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 5.045e+07 | 1.853e+08 | 3.67 | - | - | - | - | - | - | - | _copy_to_iter 22%, entry_SYSCALL_64 10%, do_syscall_64 9% |
| sng-vdso | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 90% | 1.037e+09 | 3.935e+09 | 3.79 | - | - | - | - | - | - | - | 0x000000000000087b 56%, __vdso_gettimeofday 9%, __vdso_clock_gettime 6% |
| wisp-futex1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 6.765e+07 | 2.604e+08 | 3.85 | - | - | - | - | - | - | - | gup_fast_fallback 16%, entry_SYSCALL_64 14%, do_syscall_64 13% |
| wisp-pthread_mutex2 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 102% | 2.372e+09 | 9.227e+09 | 3.89 | - | - | - | - | - | - | - | testcase 34%, pthread_mutex_lock 28%, pthread_mutex_unlock 27% |
| sng-mseal | stress-ng | 0% | 0% | 0% | 0% | 0% | - | 100% | 4.144e+06 | 1.569e+07 | 3.79 | - | - | - | - | - | - | - | entry_SYSCALL_64 13%, do_syscall_64 11%, clear_bhb_loop 10% |
| wisp-readseek3 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 3.214e+07 | 1.243e+08 | 3.87 | - | - | - | - | - | - | - | entry_SYSCALL_64 14%, _copy_to_iter 13%, do_syscall_64 12% |
| wis-posix_semaphore1 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 102% | 6.695e+08 | 2.566e+09 | 3.83 | - | - | - | - | - | - | - | sem_post 47%, sem_wait 44%, testcase 4% |
| wis-futex1 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 100% | 6.754e+07 | 2.594e+08 | 3.84 | - | - | - | - | - | - | - | gup_fast_fallback 16%, entry_SYSCALL_64 14%, do_syscall_64 13% |
| wis-pwrite1 | will-it-scale, threads | 0% | 0% | 0% | 0% | 0% | - | 100% | 4.383e+07 | 1.684e+08 | 3.84 | - | - | - | - | - | - | - | copy_folio_from_iter_atomic 17%, entry_SYSCALL_64 9%, do_syscall_64 8% |
| wisp-pwrite1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 4.644e+07 | 1.818e+08 | 3.92 | - | - | - | - | - | - | - | copy_folio_from_iter_atomic 16%, entry_SYSCALL_64 10%, do_syscall_64 9% |
| wisp-writeseek1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 3.114e+07 | 1.212e+08 | 3.89 | - | - | - | - | - | - | - | entry_SYSCALL_64 14%, do_syscall_64 12%, clear_bhb_loop 12% |
| wisp-poll1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 6.541e+07 | 2.531e+08 | 3.87 | - | - | - | - | - | - | - | do_sys_poll 24%, entry_SYSCALL_64 14%, do_syscall_64 13% |
| wisp-pthread_mutex3 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 102% | 2.391e+09 | 9.253e+09 | 3.87 | - | - | - | - | - | - | - | pthread_mutex_lock 38%, pthread_mutex_unlock 28%, testcase 23% |
| wisp-readseek1 | will-it-scale, processes | 0% | 0% | 0% | 0% | 0% | - | 100% | 3.246e+07 | 1.251e+08 | 3.85 | - | - | - | - | - | - | - | entry_SYSCALL_64 14%, _copy_to_iter 13%, do_syscall_64 12% |

## Thresholds: kd on over native at 64 workers for the cases at or above each lock time share

| lock time share >= | cases | with kd data | on/native >= 1.1 | 0.95-1.1 | < 0.95 | geomean | median |
|---|---|---|---|---|---|---|---|
| 20% | 179 | 148 | 65 | 62 | 21 | 1.20 | 1.08 |
| 30% | 165 | 140 | 64 | 57 | 19 | 1.21 | 1.09 |
| 40% | 156 | 133 | 63 | 52 | 18 | 1.22 | 1.09 |
| 50% | 140 | 122 | 63 | 44 | 15 | 1.25 | 1.11 |
| 60% | 127 | 114 | 59 | 43 | 12 | 1.26 | 1.11 |
| 70% | 121 | 109 | 58 | 40 | 11 | 1.28 | 1.12 |
| 80% | 104 | 94 | 57 | 28 | 9 | 1.33 | 1.23 |
| 90% | 87 | 80 | 53 | 19 | 8 | 1.35 | 1.30 |
