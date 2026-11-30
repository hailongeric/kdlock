# Guest-only module. Preserve the experiment kernel's frame pointer/mitigations.
ifeq ($(TCLOCK_SHFL),1)
obj-m := tclock_shfl_backend_km.o
tclock_shfl_backend_km-objs := shfl_provider.o aqm.o rwaqm.o rwaqs_ntrl.o
ccflags-y += -DKERNEL_SYNCSTRESS
else ifeq ($(TCLOCK_RWSEM),1)
obj-m := tclock_rwsem_backend_km.o
tclock_rwsem_backend_km-objs := rwsem_provider.o komb_rwsem.o aqs.o combiner.o
else ifeq ($(TCLOCK_RWLOCK),1)
obj-m := tclock_rwlock_backend_km.o
tclock_rwlock_backend_km-objs := rwlock_provider.o komb_rwlock.o combiner.o
else ifeq ($(TCLOCK_MUTEX),1)
obj-m := tclock_mutex_backend_km.o
tclock_mutex_backend_km-objs := mutex_provider.o komb_mutex.o combiner.o
else
obj-m := tclock_backend_km.o
tclock_backend_km-objs := provider.o komb.o combiner.o
endif
# Match upstream RCUHT's unsanitized build for this benchmark module only.
# Keep the running kernel, frame pointers and return mitigations unchanged.
UBSAN_SANITIZE := n
ccflags-y += -I$(src)/include -DKD_SPIN_LEGACY_CALLER
TCLOCK_NUMA ?= 0
ifeq ($(TCLOCK_NUMA),1)
ccflags-y += -DNUMA_AWARE
endif
KDIR ?= /lib/modules/$(shell uname -r)/build
.PHONY: all clean
all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) W=1 modules
clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
