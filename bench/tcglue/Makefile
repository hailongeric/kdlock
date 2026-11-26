# Guest-only module; see kd_tc_glue.c. KBUILD_EXTRA_SYMBOLS: the TCLock
# spin module's Module.symvers (komb_spin_lock/unlock).
obj-m := kd_tc_glue.o
KDIR ?= /lib/modules/$(shell uname -r)/build
TCSYMS ?=
.PHONY: all clean
all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) KBUILD_EXTRA_SYMBOLS=$(TCSYMS) modules
clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
