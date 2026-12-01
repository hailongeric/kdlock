## Pool (u1, native at 16 and 64 workers)

| suite | points | with a value at 64 | CPU lock share >= 20% | >= 50% | >= 80% |
|---|---|---|---|---|---|
| real API (api_stress) | 5 | 5 | 5 | 5 | 4 |
| will-it-scale, threads | 59 | 58 | 25 | 25 | 25 |
| will-it-scale, processes | 60 | 58 | 18 | 12 | 12 |
| stress-ng | 234 | 225 | 79 | 57 | 29 |
| vm-scalability | 20 | 19 | 6 | 5 | 3 |
| perf bench epoll | 2 | 2 | 2 | 2 | 2 |
| perf bench futex | 6 | 6 | 0 | 0 | 0 |
| perf bench sched | 1 | 1 | 0 | 0 | 0 |
| hackbench | 4 | 4 | 0 | 0 | 0 |
| UnixBench | 7 | 7 | 1 | 1 | 0 |
| ebizzy | 1 | 1 | 0 | 0 | 0 |
| tlbflush | 1 | 1 | 0 | 0 | 0 |
| all | 400 | 387 | 136 | 107 | 75 |

## Candidates: lock share of busy time >= 20% at 64 workers (153), by CPU lock share

| candidate | suite | CPU lock share | of busy time | lock | busy | native 16 | native 64 | 64/16 | off/native | on/native | on/off | delegated | handbacks | hb_region | done_in_region | top symbols |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| wis-dup1 | will-it-scale, threads | 99% | 99% | spinlock | 100% | 2.448e+06 | 1.125e+06 | 0.46 | 1.02 | 2.09 | 2.04 | 56108264 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 99%, _raw_spin_lock 0%, alloc_fd 0% |
| wis-lock2 | will-it-scale, threads | 98% | 98% | spinlock | 100% | 3.658e+06 | 2.805e+06 | 0.77 | 1.05 | 1.71 | 1.62 | 57503585 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, _raw_spin_lock 1%, posix_lock_inode 0% |
| sng-fstat | stress-ng | 98% | 98% | spinlock | 100% | 2.667 | 10.66 | 4.00 | 1.00 | 1.00 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, _copy_to_user 0%, entry_SYSCALL_64 0% |
| wis-signal1 | will-it-scale, threads | 98% | 98% | spinlock | 100% | 1.009e+06 | 6.376e+05 | 0.63 | 1.04 | 0.99 | 0.95 | 18189092 | 1366 | 1366 | 0 | native_queued_spin_lock_slowpath 97%, _raw_spin_lock_irq 0%, apparmor_task_kill 0% |
| sng-chdir | stress-ng | 98% | 98% | spinlock | 100% | 275.6 | 129.6 | 0.47 | 2.05 | 1.95 | 0.95 | 522910 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 97%, lockref_put_return 0%, _raw_spin_lock 0% |
| wis-lock1 | will-it-scale, threads | 98% | 98% | spinlock | 100% | 9.495e+06 | 6.237e+06 | 0.66 | 0.98 | 2.80 | 2.86 | 104759374 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 97%, _raw_spin_lock 0%, fput 0% |
| wis-open1 | will-it-scale, threads | 97% | 97% | spinlock | 100% | 2.198e+06 | 1.23e+06 | 0.56 | 1.02 | 1.79 | 1.75 | 53080586 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 97%, _raw_spin_lock 0%, init_file 0% |
| api-ofd | real API (api_stress) | 97% | 98% | spinlock | 99% | 1.49e+06 | 9.684e+05 | 0.65 | 1.19 | 2.59 | 2.17 | 22605261 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, posix_test_lock 1%, _copy_to_user 0% |
| wis-open2 | will-it-scale, threads | 97% | 97% | spinlock | 100% | 2.144e+06 | 1.268e+06 | 0.59 | 1.06 | 1.81 | 1.71 | 55295633 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 97%, _raw_spin_lock 0%, init_file 0% |
| wis-fallocate2 | will-it-scale, threads | 97% | 97% | spinlock | 100% | 2.226e+06 | 1.106e+06 | 0.50 | 0.97 | 1.75 | 1.80 | 46227641 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __srcu_read_unlock 0%, dquot_add_space 0% |
| wisp-fallocate2 | will-it-scale, processes | 97% | 97% | spinlock | 100% | 2.224e+06 | 1.103e+06 | 0.50 | 0.97 | 1.76 | 1.82 | 46254382 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __srcu_read_unlock 1%, dquot_add_space 0% |
| wisp-fallocate1 | will-it-scale, processes | 97% | 97% | spinlock | 100% | 2.153e+06 | 1.083e+06 | 0.50 | 1.03 | 1.83 | 1.77 | 47266857 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __srcu_read_unlock 1%, dquot_add_space 0% |
| wis-fallocate1 | will-it-scale, threads | 96% | 96% | spinlock | 100% | 2.159e+06 | 1.07e+06 | 0.50 | 1.06 | 1.84 | 1.75 | 47006015 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __srcu_read_unlock 1%, dquot_add_space 0% |
| vms-mremap-xread-rand-mt | vm-scalability | 96% | 96% | spinlock | 100% | 2.225e+07 | 7.451e+06 | 0.33 | 1.04 | 1.40 | 1.34 | 85354285 | 773 | 0 | 0 | native_queued_spin_lock_slowpath 96%, __filemap_add_folio 1%, smp_call_function_many_cond 0% |
| wis-pthread_mutex4 | will-it-scale, threads | 96% | 96% | spinlock | 100% | 1.523e+07 | 1.11e+07 | 0.73 | 1.12 | 1.29 | 1.15 | 37028092 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, pthread_mutex_lock 1%, futex_hash 0% |
| wis-pthread_mutex3 | will-it-scale, threads | 96% | 96% | spinlock | 100% | 1.299e+07 | 1.132e+07 | 0.87 | 1.18 | 1.31 | 1.12 | 37935036 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, pthread_mutex_lock 1%, futex_hash 0% |
| wis-open3 | will-it-scale, threads | 96% | 96% | spinlock | 100% | 2.318e+06 | 1.258e+06 | 0.54 | 1.02 | 1.79 | 1.76 | 54845357 | 71 | 0 | 0 | native_queued_spin_lock_slowpath 95%, lockref_put_return 1%, _raw_spin_lock 0% |
| vms-mmap-xread-rand-mt | vm-scalability | 96% | 96% | spinlock | 129% | 1.112e+07 | 3.774e+06 | 0.34 | 0.98 | 1.49 | 1.52 | 92836106 | 13 | 0 | 0 | native_queued_spin_lock_slowpath 95%, __filemap_add_folio 0%, folio_add_lru 0% |
| wis-pthread_mutex1 | will-it-scale, threads | 96% | 96% | spinlock | 100% | 1.445e+07 | 1.059e+07 | 0.73 | 1.05 | 1.39 | 1.32 | 37009432 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 95%, pthread_mutex_lock 1%, futex_hash 0% |
| pbe-ctl | perf bench epoll | 95% | 98% | mutex/rwsem | 97% | 1.618e+05 | 2.271e+04 | 0.14 | 1.37 | 2.39 | 1.74 | 10408147 | 249 | 249 | 0 | osq_lock 84%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 1% |
| wis-pthread_mutex5 | will-it-scale, threads | 95% | 95% | spinlock | 100% | 1.449e+07 | 1.269e+07 | 0.88 | 0.83 | 1.16 | 1.39 | 37865075 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 95%, pthread_mutex_lock 1%, futex_hash_put 1% |
| sng-link | stress-ng | 95% | 95% | spinlock | 100% | 31.6 | 29.01 | 0.92 | 0.90 | 0.89 | 1.00 | 17 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, __percpu_counter_sum 1%, _raw_spin_lock 0% |
| wis-pread2 | will-it-scale, threads | 95% | 95% | spinlock | 100% | 2.33e+06 | 1.627e+06 | 0.70 | 1.02 | 0.95 | 0.93 | 17 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, shmem_file_read_iter 1%, filemap_get_entry 1% |
| sng-dentry | stress-ng | 94% | 94% | spinlock | 100% | 1.023e+05 | 9.899e+04 | 0.97 | 0.83 | 0.83 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, __percpu_counter_sum 1%, shmem_statfs 0% |
| vms-mmap-pread-rand-mt | vm-scalability | 94% | 94% | spinlock | 101% | 1.03e+07 | 3.31e+06 | 0.32 | 1.07 | 1.34 | 1.25 | 102632993 | 768 | 0 | 0 | native_queued_spin_lock_slowpath 94%, page_vma_mapped_walk 1%, __filemap_add_folio 0% |
| wisp-pread2 | will-it-scale, processes | 94% | 94% | spinlock | 99% | 2.374e+06 | 1.58e+06 | 0.67 | 1.03 | 0.99 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, shmem_file_read_iter 1%, filemap_get_entry 1% |
| sng-rename | stress-ng | 94% | 94% | spinlock | 99% | 5.216e+05 | 4.761e+05 | 0.91 | 0.80 | 0.78 | 0.97 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 71%, osq_lock 19%, __raw_callee_save___kvm_vcpu_is_preempted 3% |
| wis-readseek2 | will-it-scale, threads | 93% | 94% | spinlock | 99% | 2.401e+06 | 1.506e+06 | 0.63 | 1.07 | 0.99 | 0.93 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, filemap_get_entry 1%, shmem_file_read_iter 1% |
| wisp-readseek2 | will-it-scale, processes | 93% | 94% | spinlock | 99% | 2.45e+06 | 1.543e+06 | 0.63 | 1.00 | 0.99 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, shmem_file_read_iter 1%, filemap_get_entry 1% |
| sng-epollmany | stress-ng | 93% | 98% | mutex/rwsem | 95% | 1.009e+04 | 1.358e+04 | 1.35 | 1.14 | 0.66 | 0.58 | 257966 | 80 | 80 | 0 | osq_lock 83%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 2% |
| wisp-unlink2 | will-it-scale, processes | 92% | 92% | spinlock | 100% | 1.235e+06 | 7.167e+05 | 0.58 | 1.04 | 1.11 | 1.07 | 3081422 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 90%, _raw_spin_lock 2%, dquot_free_inode 0% |
| sng-dirmany | stress-ng | 92% | 92% | spinlock | 100% | 8.514e+05 | 8.395e+05 | 0.99 | 1.05 | 1.30 | 1.24 | 10476293 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 91%, _raw_spin_lock 1%, __d_lookup_rcu 0% |
| api-seek | real API (api_stress) | 91% | 97% | mutex/rwsem | 94% | 9.405e+05 | 9.22e+05 | 0.98 | 1.89 | 1.88 | 0.99 | 10345 | 918 | 0 | 0 | osq_lock 83%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 1% |
| wisp-unlink1 | will-it-scale, processes | 91% | 96% | mutex/rwsem | 95% | 2.581e+05 | 1.758e+05 | 0.68 | 1.67 | 1.01 | 0.61 | 904534 | 2436 | 426 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| wis-unlink1 | will-it-scale, threads | 91% | 96% | mutex/rwsem | 95% | 2.602e+05 | 1.742e+05 | 0.67 | 1.67 | 0.99 | 0.59 | 540047 | 30322 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, rwsem_spin_on_owner 1% |
| wis-unlink2 | will-it-scale, threads | 91% | 91% | spinlock | 100% | 1.232e+06 | 6.96e+05 | 0.57 | 1.05 | 1.11 | 1.06 | 6344528 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 89%, _raw_spin_lock 2%, generic_permission 0% |
| wisp-mmap1 | will-it-scale, processes | 91% | 91% | spinlock | 100% | 2.702e+06 | 2.101e+06 | 0.78 | 1.16 | 0.91 | 0.78 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 91%, percpu_counter_add_batch 1%, unmap_page_range 0% |
| sng-netlink-task | stress-ng | 91% | 97% | mutex/rwsem | 94% | 5.911e+05 | 5.631e+05 | 0.95 | 1.56 | 1.56 | 1.00 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 1% |
| api-pipe | real API (api_stress) | 91% | 97% | mutex/rwsem | 94% | 4.774e+05 | 4.524e+05 | 0.95 | 1.65 | 1.23 | 0.74 | 2232902 | 1622 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 1% |
| sng-mknod | stress-ng | 91% | 97% | spinlock | 94% | 4.398e+04 | 3.646e+04 | 0.83 | 1.17 | 1.10 | 0.94 | 20840 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, down_read 0%, _raw_spin_lock 0% |
| sng-rlimit | stress-ng | 90% | 91% | spinlock | 99% | 16 | 64.04 | 4.00 | 1.00 | 1.00 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 91%, lockref_put_return 1%, lockref_get_not_dead 1% |
| sng-membarrier | stress-ng | 90% | 96% | mutex/rwsem | 94% | 628.3 | 2071 | 3.30 | 0.98 | 0.98 | 1.00 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 1% |
| wisp-mmap2 | will-it-scale, processes | 90% | 91% | spinlock | 99% | 2.659e+06 | 2.03e+06 | 0.76 | 1.16 | 0.92 | 0.79 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 91%, percpu_counter_add_batch 1%, unmap_page_range 1% |
| sng-munmap | stress-ng | 90% | 93% | mutex/rwsem | 97% | 5.794e+05 | 3.842e+05 | 0.66 | 1.52 | 1.46 | 0.96 | 4982701 | 272 | 272 | 0 | osq_lock 79%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| wisp-pwrite3 | will-it-scale, processes | 90% | 97% | mutex/rwsem | 93% | 2.223e+06 | 1.263e+06 | 0.57 | 1.68 | 1.69 | 1.01 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| wis-pwrite3 | will-it-scale, threads | 90% | 97% | mutex/rwsem | 93% | 2.231e+06 | 1.253e+06 | 0.56 | 1.60 | 1.34 | 0.83 | 20014864 | 176 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| wisp-writeseek3 | will-it-scale, processes | 90% | 97% | mutex/rwsem | 93% | 2.131e+06 | 1.284e+06 | 0.60 | 1.48 | 1.53 | 1.04 | 0 | 0 | 0 | 0 | osq_lock 81%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| wis-brk2 | will-it-scale, threads | 90% | 96% | mutex/rwsem | 93% | 7.037e+05 | 2.597e+05 | 0.37 | 2.91 | 1.49 | 0.51 | 208 | 677 | 0 | 0 | osq_lock 81%, __raw_callee_save___kvm_vcpu_is_preempted 13%, rwsem_spin_on_owner 1% |
| sng-sockdiag | stress-ng | 90% | 90% | spinlock | 99% | 8.326e+07 | 8.069e+07 | 0.97 | 0.94 | 0.94 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 70%, _raw_spin_lock 19%, memcpy 1% |
| sng-pty | stress-ng | 89% | 96% | mutex/rwsem | 93% | 105.6 | 478.3 | 4.53 | 1.32 | 1.34 | 1.01 | 4985 | 0 | 0 | 0 | osq_lock 81%, __raw_callee_save___kvm_vcpu_is_preempted 13%, mutex_spin_on_owner 2% |
| wis-writeseek3 | will-it-scale, threads | 89% | 96% | mutex/rwsem | 92% | 2.324e+06 | 1.337e+06 | 0.58 | 1.36 | 1.25 | 0.92 | 20107195 | 168 | 0 | 0 | osq_lock 81%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| sng-zombie | stress-ng | 88% | 95% | spinlock | 93% | 1.501e+06 | 1.447e+06 | 0.96 | 0.95 | 1.53 | 1.61 | 7914148 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 93%, put_pid 1%, get_task_pid 1% |
| wis-mmap2 | will-it-scale, threads | 88% | 96% | mutex/rwsem | 91% | 3.463e+05 | 1.812e+05 | 0.52 | 2.01 | 1.96 | 0.98 | 0 | 1620 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, rwsem_spin_on_owner 1% |
| sng-dirdeep | stress-ng | 87% | 93% | spinlock | 94% | 1.003e+05 | 1.832e+04 | 0.18 | 1.00 | 1.00 | 1.00 | 1745 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 93%, __d_lookup_rcu 3%, link_path_walk 1% |
| wis-brk1 | will-it-scale, threads | 87% | 96% | mutex/rwsem | 91% | 7.146e+05 | 3.771e+05 | 0.53 | 1.98 | 1.96 | 0.99 | 820 | 610 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| sng-dnotify | stress-ng | 87% | 91% | mutex/rwsem | 96% | 5.345e+04 | 5.054e+04 | 0.95 | 1.47 | 1.47 | 1.00 | 3073 | 0 | 0 | 0 | osq_lock 77%, __raw_callee_save___kvm_vcpu_is_preempted 11%, mutex_spin_on_owner 1% |
| sng-xattr | stress-ng | 87% | 96% | spinlock | 91% | 67.17 | 63.85 | 0.95 | 1.00 | 1.00 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 96%, strcmp 0%, shmem_xattr_handler_set 0% |
| sng-handle | stress-ng | 87% | 98% | spinlock | 89% | 1.493e+05 | 1.49e+05 | 1.00 | 1.13 | 1.08 | 0.95 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, _raw_spin_lock 0%, lockref_put_return 0% |
| sng-chown | stress-ng | 86% | 97% | mutex/rwsem | 89% | 1.112e+05 | 9.449e+04 | 0.85 | 1.68 | 1.15 | 0.69 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 1% |
| api-setfd | real API (api_stress) | 86% | 98% | spinlock | 88% | 1.812e+06 | 1.85e+06 | 1.02 | 1.18 | 3.26 | 2.75 | 40669669 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 98%, fput 0%, _raw_spin_lock 0% |
| sng-chmod | stress-ng | 86% | 97% | mutex/rwsem | 89% | 6362 | 5732 | 0.90 | 1.05 | 1.64 | 1.56 | 0 | 0 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, native_queued_spin_lock_slowpath 2% |
| sng-umask | stress-ng | 85% | 95% | spinlock | 90% | 698.2 | 635.9 | 0.91 | 1.36 | 1.12 | 0.82 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, __percpu_counter_sum 1%, _raw_spin_lock 0% |
| sng-io | stress-ng | 85% | 96% | spinlock | 89% | 1.39e+04 | 1.145e+04 | 0.82 | 1.21 | 1.11 | 0.92 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 95%, down_read 1%, _raw_spin_lock 0% |
| wis-mmap1 | will-it-scale, threads | 85% | 96% | mutex/rwsem | 89% | 2.949e+05 | 1.219e+05 | 0.41 | 2.04 | 1.98 | 0.97 | 0 | 2671 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 2% |
| wis-writeseek2 | will-it-scale, threads | 85% | 96% | mutex/rwsem | 88% | 9.252e+05 | 6.33e+05 | 0.68 | 1.48 | 2.91 | 1.97 | 10107056 | 22 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| sng-full | stress-ng | 84% | 84% | spinlock | 100% | 1.964e+06 | 1.92e+06 | 0.98 | 1.12 | 1.05 | 0.94 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 84%, lockref_put_return 3%, lockref_get_not_dead 2% |
| wisp-pwrite2 | will-it-scale, processes | 84% | 97% | mutex/rwsem | 87% | 9.996e+05 | 6.644e+05 | 0.66 | 1.44 | 1.41 | 0.98 | 0 | 784 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 13%, rwsem_spin_on_owner 1% |
| sng-seal | stress-ng | 84% | 84% | spinlock | 100% | 8.384e+05 | 7.97e+05 | 0.95 | 1.11 | 1.52 | 1.37 | 14212950 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 83%, _raw_spin_lock 1%, entry_SYSCALL_64 1% |
| wis-pwrite2 | will-it-scale, threads | 84% | 97% | mutex/rwsem | 87% | 9.826e+05 | 6.302e+05 | 0.64 | 1.12 | 3.15 | 2.83 | 23716495 | 153 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| wisp-writeseek2 | will-it-scale, processes | 84% | 97% | mutex/rwsem | 87% | 9.939e+05 | 6.652e+05 | 0.67 | 1.39 | 1.06 | 0.76 | 0 | 954 | 0 | 0 | osq_lock 82%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| sng-fsize | stress-ng | 82% | 89% | spinlock | 93% | 2.115e+05 | 2.108e+05 | 1.00 | 1.02 | 1.01 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 88%, shmem_add_to_page_cache 1%, lru_gen_add_folio 0% |
| sng-fcntl | stress-ng | 82% | 92% | spinlock | 90% | 1.256e+05 | 8.648e+04 | 0.69 | 1.16 | 1.07 | 0.92 | 152168 | 375 | 12 | 0 | native_queued_spin_lock_slowpath 91%, _raw_spin_lock 1%, entry_SYSCALL_64 1% |
| pbe-wait | perf bench epoll | 82% | 94% | mutex/rwsem | 88% | 3.86e+04 | 7733 | 0.20 | 1.01 | 1.03 | 1.02 | 0 | 0 | 0 | 0 | osq_lock 79%, __raw_callee_save___kvm_vcpu_is_preempted 12%, mutex_spin_on_owner 1% |
| sng-sigstop | stress-ng | 82% | 84% | spinlock | 97% | 1.91e+06 | 2.5e+06 | 1.31 | 1.06 | 1.01 | 0.95 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 83%, inc_rlimit_get_ucounts 1%, dec_rlimit_put_ucounts 1% |
| sng-schedpolicy | stress-ng | 82% | 91% | mutex/rwsem | 90% | 8.08e+05 | 6.854e+05 | 0.85 | 1.40 | 1.39 | 0.99 | 0 | 0 | 0 | 0 | osq_lock 77%, __raw_callee_save___kvm_vcpu_is_preempted 12%, mutex_spin_on_owner 1% |
| sng-shm | stress-ng | 80% | 89% | spinlock | 90% | 3705 | 3382 | 0.91 | 1.16 | 1.58 | 1.37 | 16128682 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 88%, asm_exc_page_fault 1%, copy_page_range 1% |
| vms-small-allocs | vm-scalability | 79% | 82% | mutex/rwsem | 97% | 2.494e+07 | 1.965e+07 | 0.79 | 1.60 | 2.77 | 1.73 | 8993258 | 0 | 0 | 0 | osq_lock 69%, __raw_callee_save___kvm_vcpu_is_preempted 11%, do_access 5% |
| sng-msync | stress-ng | 79% | 82% | spinlock | 96% | 1.483e+06 | 1.967e+06 | 1.33 | 1.02 | 0.98 | 0.96 | 38 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 81%, entry_SYSCALL_64 1%, do_syscall_64 1% |
| sng-vfork | stress-ng | 79% | 80% | spinlock | 98% | 1.615e+05 | 1.724e+05 | 1.07 | 1.05 | 1.03 | 0.98 | 966731 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 77%, sched_balance_find_dst_group 1%, queued_write_lock_slowpath 1% |
| sng-sockfd | stress-ng | 78% | 94% | spinlock | 84% | 1.041e+06 | 9.911e+05 | 0.95 | 1.07 | 2.02 | 1.89 | 24766691 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 93%, _raw_spin_lock 1%, lockref_put_return 0% |
| api-xattr | real API (api_stress) | 78% | 93% | mutex/rwsem | 84% | 1.794e+06 | 1.667e+06 | 0.93 | 1.91 | 1.82 | 0.96 | 0 | 0 | 0 | 0 | osq_lock 78%, __raw_callee_save___kvm_vcpu_is_preempted 12%, rwsem_spin_on_owner 1% |
| sng-wait | stress-ng | 74% | 74% | spinlock | 100% | 4.178e+04 | 7.873e+04 | 1.88 | 0.98 | 1.00 | 1.02 | 7 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 72%, apparmor_task_kill 4%, _raw_read_lock 1% |
| sng-filename | stress-ng | 74% | 76% | spinlock | 97% | 6.985e+04 | 8.012e+04 | 1.15 | 1.07 | 1.10 | 1.03 | 8522565 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 75%, lockref_put_return 5%, lockref_get_not_dead 4% |
| sng-file-ioctl | stress-ng | 73% | 80% | spinlock | 91% | 5.034e+04 | 5.368e+04 | 1.07 | 1.02 | 1.03 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 80%, shmem_get_folio_gfp 3%, shmem_fallocate 1% |
| sng-ptrace | stress-ng | 72% | 96% | spinlock | 75% | 1.287e+06 | 9.91e+05 | 0.77 | 1.33 | 1.28 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, _raw_read_lock 1%, _raw_read_unlock 1% |
| sng-fd-abuse | stress-ng | 71% | 71% | spinlock | 99% | 5.152e+07 | 4.918e+07 | 0.95 | 1.06 | 1.72 | 1.62 | 15788295 | 1 | 1 | 0 | native_queued_spin_lock_slowpath 70%, entry_SYSCALL_64 3%, do_syscall_64 3% |
| sng-dev-shm | stress-ng | 69% | 73% | spinlock | 94% | 43.67 | 128.3 | 2.94 | 0.94 | 1.09 | 1.16 | 9014091 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 73%, copy_mc_enhanced_fast_string 6%, shmem_get_folio_gfp 4% |
| sng-chattr | stress-ng | 68% | 77% | mutex/rwsem | 88% | 7141 | 6189 | 0.87 | 2.14 | 1.79 | 0.84 | 2679257 | 1 | 0 | 0 | osq_lock 40%, native_queued_spin_lock_slowpath 26%, __raw_callee_save___kvm_vcpu_is_preempted 6% |
| sng-clock | stress-ng | 66% | 68% | spinlock | 97% | 1.875e+05 | 2.146e+05 | 1.15 | 1.06 | 1.05 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 63%, ktime_get_update_offsets_now 15%, _raw_spin_lock_irqsave 5% |
| sng-flock | stress-ng | 66% | 71% | spinlock | 93% | 1.153e+06 | 1.031e+06 | 0.89 | 1.05 | 1.01 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 68%, __percpu_down_read 2%, flock_lock_inode 2% |
| sng-ioprio | stress-ng | 65% | 78% | spinlock | 84% | 1.831e+05 | 2.845e+05 | 1.55 | 1.00 | 0.95 | 0.96 | 4 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 60%, _raw_spin_lock 18%, __do_sys_ioprio_get 6% |
| vms-lru-file-mmap-read-rand | vm-scalability | 65% | 65% | spinlock | 103% | 4.447e+07 | 1.045e+07 | 0.23 | 1.02 | 1.03 | 1.00 | 372774 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 65%, smp_call_function_many_cond 14%, __filemap_add_folio 5% |
| sng-physpage | stress-ng | 65% | 67% | mutex/rwsem | 97% | 1.032e+06 | 1.105e+06 | 1.07 | 1.09 | 1.14 | 1.04 | 0 | 0 | 0 | 0 | osq_lock 50%, __raw_callee_save___kvm_vcpu_is_preempted 7%, _raw_spin_lock 4% |
| sng-secretmem | stress-ng | 64% | 64% | spinlock | 101% | 2.289e+05 | 1.222e+05 | 0.53 | 1.08 | 1.06 | 0.98 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 63%, smp_call_function_many_cond 19%, native_flush_tlb_one_user 3% |
| sng-fault | stress-ng | 63% | 63% | spinlock | 100% | 3.948e+05 | 6.486e+05 | 1.64 | 1.13 | 1.08 | 0.96 | 8062614 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 61%, asm_exc_page_fault 2%, _raw_spin_lock 2% |
| sng-sysinfo | stress-ng | 62% | 72% | spinlock | 86% | 1.565e+04 | 9374 | 0.60 | 1.09 | 1.08 | 0.99 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 71%, lockref_put_return 2%, down_read 2% |
| sng-fpunch | stress-ng | 61% | 68% | spinlock | 91% | 3.324e+05 | 1.217e+06 | 3.66 | 1.12 | 1.08 | 0.97 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 45%, rwsem_spin_on_owner 16%, do_syscall_64 3% |
| sng-rawudp | stress-ng | 59% | 61% | spinlock | 97% | 3.113e+05 | 8.746e+04 | 0.28 | 0.97 | 1.04 | 1.07 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 56%, sock_rfree 5%, _raw_spin_lock_irqsave 4% |
| sng-mremap | stress-ng | 57% | 64% | spinlock | 89% | 750.8 | 5932 | 7.90 | 1.12 | 1.09 | 0.98 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 59%, stress_mmap_check 11%, stress_mmap_set 8% |
| sng-dir | stress-ng | 56% | 56% | spinlock | 100% | 1.718e+05 | 1.738e+05 | 1.01 | 0.54 | 0.58 | 1.09 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 54%, apparmor_file_free_security 5%, apparmor_file_alloc_security 5% |
| sng-filehole | stress-ng | 55% | 55% | spinlock | 100% | 2.594e+06 | 4.937e+06 | 1.90 | 1.10 | 1.05 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 54%, stress_filehole_io 6%, page_counter_uncharge 2% |
| sng-memfd | stress-ng | 54% | 58% | spinlock | 93% | 1012 | 3222 | 3.18 | 1.06 | 1.09 | 1.03 | 10476772 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 56%, shmem_add_to_page_cache 4%, asm_exc_page_fault 2% |
| ub-execl | UnixBench | 54% | 75% | mutex/rwsem | 72% | 2.985e+04 | 2.724e+04 | 0.91 | 1.08 | 1.05 | 0.98 | 10486228 | 494 | 494 | 0 | osq_lock 62%, __raw_callee_save___kvm_vcpu_is_preempted 10%, rwsem_spin_on_owner 2% |
| sng-copy-file | stress-ng | 53% | 65% | spinlock | 80% | 4.663e+04 | 5.675e+04 | 1.22 | 1.07 | 0.92 | 0.86 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 65%, folio_unlock 21%, memcpy 5% |
| sng-vforkmany | stress-ng | 51% | 79% | spinlock | 65% | 2.901e+05 | 3.458e+05 | 1.19 | 1.02 | 0.99 | 0.97 | 713100 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 75%, queued_write_lock_slowpath 1%, sched_balance_find_dst_group 1% |
| sng-open | stress-ng | 51% | 51% | spinlock | 99% | 1.237e+06 | 1.569e+06 | 1.27 | 1.12 | 0.84 | 0.75 | 15012373 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 48%, lockref_get_not_dead 6%, lockref_put_return 6% |
| sng-unlink | stress-ng | 50% | 79% | spinlock | 64% | 770.8 | 667.4 | 0.87 | 1.09 | 1.19 | 1.10 | 11391475 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 71%, rwsem_spin_on_owner 6%, generic_permission 2% |
| sng-rawsock | stress-ng | 50% | 55% | spinlock | 91% | 9.068e+06 | 1.159e+07 | 1.28 | 0.98 | 1.22 | 1.24 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 51%, raw_local_deliver 19%, __sock_queue_rcv_skb 3% |
| sng-shm-sysv | stress-ng | 49% | 59% | mutex/rwsem | 85% | 1.43e+04 | 1.156e+04 | 0.81 | 0.94 | 0.94 | 1.00 | 5048 | 1310 | 416 | 0 | osq_lock 43%, __raw_callee_save___kvm_vcpu_is_preempted 6%, native_queued_spin_lock_slowpath 4% |
| wisp-lock2 | will-it-scale, processes | 49% | 54% | spinlock | 91% | 1.049e+06 | 3.712e+05 | 0.35 | 0.96 | 0.91 | 0.95 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 49%, _raw_spin_lock 3%, posix_locks_conflict 3% |
| sng-procfs | stress-ng | 49% | 66% | spinlock | 74% | 2533 | 2657 | 1.05 | 0.79 | 0.85 | 1.07 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 65%, established_get_first 5%, proc_reg_read_iter 4% |
| sng-sockmany | stress-ng | 48% | 49% | spinlock | 97% | 4.723e+04 | 5.182e+04 | 1.10 | 1.28 | 1.45 | 1.13 | 0 | 0 | 0 | 0 | __inet_check_established 27%, native_queued_spin_lock_slowpath 26%, _raw_spin_lock_bh 22% |
| wisp-page_fault1 | will-it-scale, processes | 48% | 48% | spinlock | 99% | 3.005e+06 | 7.109e+06 | 2.37 | 1.08 | 1.02 | 0.95 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 26%, _raw_spin_lock 22%, testcase 10% |
| sng-landlock | stress-ng | 46% | 63% | spinlock | 73% | 959 | 603 | 0.63 | 1.83 | 1.87 | 1.02 | 146815 | 4554 | 27 | 0 | native_queued_spin_lock_slowpath 61%, lockref_get_not_dead 2%, path_init 2% |
| sng-seccomp | stress-ng | 46% | 51% | mutex/rwsem | 90% | 5160 | 8486 | 1.64 | 1.25 | 1.18 | 0.95 | 1598 | 0 | 0 | 0 | osq_lock 41%, do_jit 13%, __raw_callee_save___kvm_vcpu_is_preempted 7% |
| sng-rawpkt | stress-ng | 44% | 49% | spinlock | 90% | 4.963e+05 | 8.726e+04 | 0.18 | 1.06 | 1.10 | 1.04 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 47%, packet_rcv 38%, sk_skb_reason_drop 2% |
| sng-filerace | stress-ng | 42% | 43% | spinlock | 98% | 6829 | 1.571e+04 | 2.30 | 1.14 | 1.09 | 0.95 | 8458145 | 12 | 0 | 0 | native_queued_spin_lock_slowpath 35%, atime_needs_update 6%, find_positive_dentry 6% |
| sng-getdent | stress-ng | 42% | 42% | rwlock | 100% | 1.195e+06 | 1.419e+06 | 1.19 | 0.97 | 0.80 | 0.83 | 87456 | 0 | 0 | 0 | _raw_read_unlock 40%, _raw_read_lock 40%, __d_lookup 2% |
| sng-session | stress-ng | 40% | 40% | spinlock | 99% | 1.286e+04 | 1.75e+04 | 1.36 | 0.98 | 0.98 | 1.00 | 534433 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 16%, osq_lock 11%, _raw_spin_lock_irqsave 6% |
| sng-sigchld | stress-ng | 39% | 40% | mutex/rwsem | 96% | 4.301e+04 | 6.812e+04 | 1.58 | 1.15 | 1.02 | 0.89 | 2460162 | 0 | 0 | 0 | osq_lock 23%, native_queued_spin_lock_slowpath 6%, rwsem_spin_on_owner 4% |
| sng-pidfd | stress-ng | 36% | 38% | mutex/rwsem | 96% | 4.188e+04 | 6.623e+04 | 1.58 | 1.06 | 0.96 | 0.90 | 2575220 | 0 | 0 | 0 | osq_lock 22%, native_queued_spin_lock_slowpath 5%, rwsem_spin_on_owner 4% |
| wisp-brk1 | will-it-scale, processes | 36% | 36% | spinlock | 100% | 1.837e+07 | 5.368e+07 | 2.92 | 1.00 | 0.94 | 0.94 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 35%, __refill_objects_node 3%, mas_wr_node_store 3% |
| wisp-tlb_flush2 | will-it-scale, processes | 36% | 36% | spinlock | 100% | 4.397e+06 | 1.332e+07 | 3.03 | 0.99 | 0.99 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 35%, asm_exc_page_fault 11%, sync_regs 6% |
| sng-exit-group | stress-ng | 36% | 37% | spinlock | 96% | 2434 | 7298 | 3.00 | 1.03 | 0.81 | 0.79 | 438306 | 12231 | 0 | 0 | native_queued_spin_lock_slowpath 33%, pvclock_clocksource_read_nowd 2%, sched_balance_find_dst_group 2% |
| sng-dynlib | stress-ng | 33% | 34% | mutex/rwsem | 99% | 1.755e+04 | 2.386e+04 | 1.36 | 0.89 | 0.95 | 1.07 | 2338051 | 394 | 394 | 0 | osq_lock 19%, next_uptodate_folio 12%, native_queued_spin_lock_slowpath 6% |
| sng-ramfs | stress-ng | 33% | 49% | spinlock | 67% | 2.101e+04 | 1.686e+04 | 0.80 | 1.14 | 1.12 | 0.98 | 30085 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 32%, rwsem_spin_on_owner 5%, osq_lock 5% |
| vms-lru-file-mmap-read | vm-scalability | 32% | 51% | spinlock | 63% | 9.896e+07 | 9.766e+07 | 0.99 | 0.99 | 1.00 | 1.01 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 50%, kernel_init_pages 20%, do_rw_once 4% |
| wisp-page_fault2 | will-it-scale, processes | 30% | 32% | spinlock | 93% | 1.99e+06 | 3.907e+06 | 1.96 | 1.02 | 0.99 | 0.97 | 2025389 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 32%, copy_mc_enhanced_fast_string 22%, xas_load 11% |
| wisp-brk2 | will-it-scale, processes | 28% | 28% | spinlock | 100% | 1.679e+07 | 5.193e+07 | 3.09 | 1.00 | 0.94 | 0.94 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 27%, __vma_start_exclude_readers 4%, __refill_objects_node 3% |
| sng-ring-pipe | stress-ng | 24% | 25% | spinlock | 98% | 3.296e+06 | 1.191e+07 | 3.61 | 1.02 | 1.04 | 1.02 | 0 | 0 | 0 | 0 | _raw_spin_lock_irqsave 24%, pipe_poll 14%, __pollwait 9% |
| sng-locka | stress-ng | 24% | 27% | spinlock | 91% | 3.043e+06 | 4.767e+06 | 1.57 | 1.03 | 1.07 | 1.03 | 0 | 0 | 0 | 0 | posix_lock_inode 62%, native_queued_spin_lock_slowpath 24%, _raw_spin_lock 3% |
| sng-lockofd | stress-ng | 23% | 23% | spinlock | 97% | 4.864e+06 | 1.164e+07 | 2.39 | 0.82 | 0.83 | 1.01 | 0 | 0 | 0 | 0 | posix_lock_inode 59%, native_queued_spin_lock_slowpath 19%, _raw_spin_lock 4% |
| sng-sync-file | stress-ng | 21% | 31% | spinlock | 69% | 118.6 | 755.7 | 6.37 | 1.02 | 1.02 | 1.00 | 0 | 0 | 0 | 0 | shmem_add_to_page_cache 39%, native_queued_spin_lock_slowpath 30%, __rcu_read_lock 7% |
| sng-sighup | stress-ng | 21% | 23% | mutex/rwsem | 94% | 2.089e+04 | 3.238e+04 | 1.55 | 1.14 | 1.05 | 0.92 | 1792011 | 0 | 0 | 0 | osq_lock 11%, folios_put_refs 6%, unmap_page_range 6% |
| sng-netlink-proc | stress-ng | 21% | 21% | mutex/rwsem | 99% | 5352 | 7128 | 1.33 | 1.06 | 0.95 | 0.89 | 1551748 | 0 | 0 | 0 | osq_lock 11%, netlink_broadcast_filtered 11%, folios_put_refs 6% |
| sng-chroot | stress-ng | 21% | 21% | mutex/rwsem | 99% | 3.161e+04 | 5.639e+04 | 1.78 | 0.94 | 0.97 | 1.03 | 1459172 | 0 | 0 | 0 | osq_lock 11%, folios_put_refs 7%, unmap_page_range 6% |
| ub-spawn | UnixBench | 20% | 26% | spinlock | 76% | 6.101e+04 | 9.239e+04 | 1.51 | 1.04 | 1.02 | 0.98 | 1649562 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 20%, next_uptodate_folio 11%, folios_put_refs 7% |
| sng-pthread | stress-ng | 19% | 28% | spinlock | 69% | 1.607e+05 | 2.325e+05 | 1.45 | 0.99 | 0.96 | 0.97 | 470085 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 21%, _raw_spin_lock 4%, sched_balance_find_dst_group 3% |
| sng-inotify | stress-ng | 17% | 55% | spinlock | 31% | 55.41 | 199.2 | 3.59 | 1.08 | 1.08 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 51%, pv_native_safe_halt 3%, ktime_get 2% |
| sng-touch | stress-ng | 14% | 94% | spinlock | 15% | 3.384e+05 | 3.355e+05 | 0.99 | 1.32 | 1.10 | 0.83 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 94%, __percpu_counter_sum 1%, lockref_put_return 0% |
| sng-mmapcow | stress-ng | 12% | 21% | spinlock | 54% | 2.261e+06 | 3.91e+06 | 1.73 | 0.92 | 0.95 | 1.04 | 38171 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 21%, shmem_add_to_page_cache 17%, down_write_killable 7% |
| wis-page_fault1 | will-it-scale, threads | 8% | 31% | spinlock | 27% | 2.991e+06 | 4.328e+06 | 1.45 | 1.08 | 0.99 | 0.92 | 0 | 0 | 0 | 0 | _raw_spin_lock 30%, charge_memcg 14%, asm_exc_page_fault 7% |
| sng-env | stress-ng | 8% | 33% | spinlock | 24% | 5589 | 5066 | 0.91 | 1.02 | 0.99 | 0.97 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 19%, asm_exc_page_fault 17%, _raw_spin_lock 14% |
| sng-sockpair | stress-ng | 8% | 28% | spinlock | 28% | 1.181e+06 | 1.601e+06 | 1.36 | 1.01 | 0.94 | 0.93 | 819247 | 764 | 0 | 0 | native_queued_spin_lock_slowpath 25%, page_counter_uncharge 14%, apparmor_socket_post_create 4% |
| sng-mmap | stress-ng | 7% | 25% | spinlock | 26% | 783.4 | 4591 | 5.86 | 1.01 | 1.01 | 1.00 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 23%, __refill_objects_node 4%, __mmap_region 3% |
| sng-clone | stress-ng | 6% | 33% | spinlock | 19% | 1514 | 888.3 | 0.59 | 1.71 | 1.39 | 0.81 | 7466 | 0 | 0 | 0 | _raw_spin_lock_irqsave 17%, copy_page_range 11%, mutex_spin_on_owner 7% |
| sng-mmaptorture | stress-ng | 4% | 21% | mutex/rwsem | 21% | 480.2 | 180.3 | 0.38 | 0.81 | 0.82 | 1.02 | 36447 | 69 | 69 | 0 | rwsem_spin_on_owner 7%, unmap_page_range 7%, vma_interval_tree_subtree_search 4% |
| sng-mlock | stress-ng | 2% | 75% | spinlock | 3% | 6.787e+04 | 1.166e+05 | 1.72 | 1.02 | 0.99 | 0.98 | 602758 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 74%, unmap_page_range 1%, mlock_folio_batch 1% |
| sng-forkheavy | stress-ng | 0% | 22% | spinlock | 2% | 435.6 | 307.9 | 0.71 | 0.95 | 0.98 | 1.03 | 19473 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 11%, mas_next_slot 6%, lzma_main 6% |
| sng-mmapmany | stress-ng | 0% | 43% | spinlock | 1% | 5.656e+05 | 6.113e+05 | 1.08 | 1.12 | 0.75 | 0.67 | 80051 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 41%, __refill_objects_node 3%, page_counter_uncharge 3% |
| sng-mmapfork | stress-ng | 0% | 63% | spinlock | 0% | 33.01 | 125.7 | 3.81 | 1.01 | 1.12 | 1.11 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 63%, __free_one_page 4%, hook_cred_free 2% |
| sng-affinity | stress-ng | 0% | 56% | spinlock | 0% | 6.692e+05 | 6.539e+05 | 0.98 | 1.01 | 0.97 | 0.96 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 53%, smp_call_function_many_cond 4%, unmap_page_range 3% |
| ub-fstime | UnixBench | 0% | 23% | spinlock | 1% | 1.872e+07 | 3.988e+07 | 2.13 | 1.07 | 1.09 | 1.02 | 0 | 0 | 0 | 0 | native_queued_spin_lock_slowpath 21%, copy_page_range 3%, asm_exc_page_fault 3% |

## Thresholds: kd on over native at 64 workers for the cases at or above each CPU lock share

| CPU lock share >= | cases | with kd data | on/native >= 1.1 | 0.95-1.1 | < 0.95 | geomean | median |
|---|---|---|---|---|---|---|---|
| 20% | 136 | 136 | 63 | 54 | 19 | 1.22 | 1.09 |
| 30% | 127 | 127 | 63 | 48 | 16 | 1.24 | 1.10 |
| 40% | 118 | 118 | 62 | 42 | 14 | 1.27 | 1.11 |
| 50% | 107 | 107 | 57 | 40 | 10 | 1.29 | 1.12 |
| 60% | 97 | 97 | 56 | 34 | 7 | 1.32 | 1.23 |
| 70% | 86 | 86 | 54 | 25 | 7 | 1.36 | 1.31 |
| 80% | 75 | 75 | 48 | 20 | 7 | 1.35 | 1.31 |
| 90% | 46 | 46 | 29 | 11 | 6 | 1.32 | 1.31 |
