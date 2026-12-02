# SPDX-License-Identifier: GPL-2.0
"""Critical-section translator.

Produces, for one lock call site, a relocated copy of the code that follows
it. The copy runs on the combiner's CPU with the stack pointer on the
origin's stack, so almost every instruction is copied byte for byte. Only
these are rewritten:

  control flow      Direct branches go to the copied target. A call pushes
                    the *source* return address and jumps, so the origin's
                    stack always holds ordinary kernel addresses and the
                    origin can take over at any instruction. Returns and
                    indirect branches compare against known targets.
  rip-relative      Displacements are recomputed for the new location.
  task identity     %gs accesses to current_task / stack canary / stack top
                    are redirected to kd_cpu fields holding the origin's
                    values. All other per-CPU accesses stay with the CPU
                    that physically executes the code.
  lock API          A release call first compares its argument with the
                    session root; equal means the section is complete. If
                    the section is itself running nested under outer
                    sessions, any other release leaves generated code so
                    the executor can tell outer roots from ordinary locks.
                    Spin-class acquires call a kernel entry that returns
                    normally when uncontended and leaves generated code,
                    with the continuation stored, when contended.
                    Sleeping-family acquires always leave generated code.
  frontiers         Instructions or callees only the origin may execute end
                    the path with an exit carrying their own address. This
                    includes voluntary scheduling points whose static call
                    is patched to something that no longer looks like one.

Every exit records the address of the first source instruction that was not
executed. The origin resumes there natively; nothing is replayed.

Assumptions (stated, not verified here): flags are dead across call, ret
and indirect branches; kernel text addresses fit a sign-extended imm32; the
image is loaded within rel32 range of kernel text.
"""

import fnmatch
import re
import struct
from collections import defaultdict

import capstone
from capstone import x86_const as X

from .kernel import (MASK64, KD_X_REGION, KD_X_OP_PINNED, KD_X_OP_USER, KD_SYM_ACQUIRE, KD_SYM_LOCAL, KD_SYM_NESTED, KD_SYM_UNLOCK,
                     KD_X_ACQUIRE,
                     KD_X_FRONTIER, KD_X_MISS_CODE, KD_X_MISS_IND, KD_X_MISS_RET, KD_X_TAIL,
                     KD_X_UNLOCK, KD_X_UNLOCK_ANC)

# ---- policy -----------------------------------------------------------------

DEFAULT_CONFIG = {
    # Static discovery follows this many direct-call edges from the site.
    # Deeper callees start as learnable exits.
    "call_depth": 5,
    "max_insns": 250000,
    # Per-CPU regions (Translator._pcpu_spans). An exit found in the
    # region's own function or at most this many calls below it makes the
    # region's start a frontier; deeper ones (slow paths: a slab page freed
    # under a sheaf flush, kfence, memcg teardown) stay in the copy as
    # KD_X_REGION exits, which kd_exec_one() counts as hb_region when one
    # is taken with the region open. None makes every exit a frontier, and
    # a call below "pcpu_walk_depth" counts as one. None since 2026-12-02
    # (0 before): sections handed back with a region open, about 10 000
    # per pass in kvfree_call_rcu() at __mod_timer(), ended in a guest whose
    # timer base and kfree_rcu per-CPU locks were held by no running task
    # (bench/results/kdclaude/micro-select-20261201-64cpu/ README section 5).
    "pcpu_near_depth": None,
    # The walk decodes and follows a region this many calls deep (its code
    # is decoded whatever "call_depth" says, so the region does not miss
    # there) and steps over deeper calls; their exits are left to the copy.
    "pcpu_walk_depth": 4,
    # An indirect call inside a region is walked through its learned
    # targets; its unknown-target exit (a target never seen before) is not
    # treated as an exit of the region (KD_X_REGION covers it at run time).
    # True treats it as an exit like any other (since 2026-12-02, with
    # "pcpu_near_depth" None: no exit is left inside a region).
    "pcpu_ind_exits": True,
    # Callees run natively: leaf helpers that do not depend on the current
    # task or on return addresses. The kd_ functions that may be called
    # natively come from the kernel's own list (KD_SYM_LOCAL); they act for
    # the origin by themselves. Any other kd_ function is a frontier.
    # Per-CPU variables the copy must not use on the executor's CPU
    # (fnmatch patterns of the symbol; an offset into it counts as the
    # symbol). An instruction that reaches one by name, directly or through
    # this_cpu_ptr(), is a frontier: the section goes back to its origin
    # before it touches it (_pcpu_refused()). Every other per-CPU variable
    # is the executor's, as before 2026-11-23. A deny list rather than an
    # allow list (the user's choice of 2026-11-23): more sections stay
    # delegable, and a new site needs no list work. The entries are data
    # bound to the CPU it belongs to, whose use for another CPU's section
    # is wrong: timers (a pinned timer would land on the executor), run
    # queues, tick, scheduler and TLB state, FPU ownership, perf contexts,
    # printk and watchdog state, exception stacks, vmalloc preload.
    "pcpu_deny": [
        "timer_bases", "hrtimer_bases", "tick_cpu_sched", "tick_cpu_device",
        "runqueues", "sched_change_ctx", "cpu_tlbstate", "cpu_tlbstate_shared",
        "fpu_fpregs_owner_ctx", "kernel_fpu_allowed", "x86_spec_ctrl_current",
        "perf_*", "pmu_*", "nbcon_*", "watchdog_*", "cea_exception_stacks",
        "hardirq_stack_ptr", "irq_work_*", "audit_cache", "ne_fit_preload_node",
        "guest_ctx_loaded",
    ],
    # Allow list in front of the deny list: a variable must match it as
    # well ("*": every variable, the default).
    "pcpu_allow": ["*"],
    # Guard in front of the copy's per-CPU accesses for an origin that was
    # pinned to its CPU before its lock call (kd_regs.pinned): the section
    # goes back to it there, because code before the call may rely on that
    # CPU's data. "all": every access of the executor's per-CPU data
    # (named, through this_cpu_ptr(), or through a register); "identity":
    # only the reads of this_cpu_off and cpu_number; "off". Never guarded:
    # the redirected identity (current task, canary, stack top) and the
    # preempt count, which already are the origin's.
    "pinned_guard": "all",
    # TLB shootdowns the copy calls natively on the executor instead of
    # handing the section back (2026-11-23). flush_tlb_mm_range(mm, ...)
    # acts for the mm it is given from whatever CPU runs it: it flushes
    # this CPU's TLB if this CPU has the mm loaded and sends IPIs to the
    # other CPUs in mm_cpumask(mm), the origin's among them, and waits
    # for them. The origin spins in its wait and answers the IPI if it
    # waits with interrupts on; a guard hands the section back in front of
    # the call when it does not (bit 1 of kd_cpu.pinned, kd_regs.wait_irqoff).
    # Interrupts must be on for the shootdown, natively as in the copy.
    "native_flush": ["flush_tlb_mm_range"],
    # Zero-padded loads (load_unaligned_zeropad()) run in the copy with an
    # entry in the image's exception table (_carried_fixup()); false makes
    # them frontiers again, as every instruction with a fixup was before.
    "zeropad_loads": True,
    # User accesses (stac ... clac windows, futex word atomics) run in the
    # copy behind a guard in front of each stac (_user_guard()), with
    # entries in the image's exception table for the accesses; false makes
    # stac and every user access frontiers again.
    "user_access": True,
    # A sleepable-class image (mutex, rwsem writer) may run a user access
    # whose fault the native kernel would handle: each such instruction gets
    # a second exit (a restart stub, Image.ex_entries), and on a fault that
    # would be handled natively the kernel continues at it instead of the
    # native fixup (kd_user_fault_restarts()): the origin gets the section
    # back at the faulting instruction with the registers of the fault and
    # takes the fault itself. Before 2026-12-02 (false) the guard handed
    # such a section back at its first stac: pipes, read() under f_pos_lock
    # and write() after fault_in_readable() never completed in the copy.
    # Spin-class images are not changed (their accesses are atomic).
    "user_restart": True,
    # A per-CPU access whose variable is not known statically: %gs with a
    # register (this_cpu_*() of a dynamically allocated variable: percpu
    # refcounts and counters, slab CPU caches), and this_cpu_ptr() whose
    # variable the short look-ahead does not find. "allow" or "frontier".
    "pcpu_unknown": "allow",
    "native": [
        "memcpy", "__memcpy", "memset", "__memset", "memmove", "__memmove",
        "memcmp", "memchr", "memchr_inv", "strlen", "strnlen", "strcmp", "strncmp",
        "strchr", "strrchr", "__sw_hweight32", "__sw_hweight64",
        "_find_first_bit", "_find_next_bit", "_find_first_zero_bit",
        "_find_next_zero_bit", "__list_add_valid_or_report",
        "__list_del_entry_valid_or_report",
        # Preemptible RCU counts read-side nesting in the task structure,
        # which only code running as that task may change. Called natively
        # they count for the executor; the kernel carries the depth over to
        # the origin (kd_rcu_sync() in kd_core.c).
        "__rcu_read_lock", "__rcu_read_unlock",
        # Native spinlocks: no task identity, and the preempt-count change
        # is measured and moved to the origin like any other. Calling them
        # spares copying the queued-spinlock slow path into every image.
        "_raw_spin_lock", "_raw_spin_lock_irq", "_raw_spin_lock_irqsave",
        "_raw_spin_lock_bh", "_raw_spin_unlock", "_raw_spin_unlock_irq",
        "_raw_spin_unlock_irqrestore", "_raw_spin_unlock_bh",
        "_raw_spin_trylock", "_raw_read_lock", "_raw_read_unlock",
        "_raw_write_lock", "_raw_write_unlock", "queued_spin_lock_slowpath",
        "native_queued_spin_lock_slowpath",
    ],
    # Calls dropped from the copy.
    "skip": ["__fentry__", "__might_sleep", "__might_resched", "__might_fault"],
    # Callees only the origin may execute: anything that can switch tasks,
    # touch user memory, or not return.
    "frontier": [
        "schedule", "__schedule", "schedule_timeout", "schedule_preempt_disabled",
        "schedule_hrtimeout", "schedule_hrtimeout_range", "schedule_hrtimeout_range_clock",
        "preempt_schedule", "preempt_schedule_notrace", "preempt_schedule_common",
        "preempt_schedule_irq", "io_schedule", "io_schedule_timeout", "yield",
        "msleep", "msleep_interruptible", "usleep_range_state",
        "__switch_to", "__switch_to_asm", "do_exit", "make_task_dead", "panic",
        "__stack_chk_fail", "_copy_from_user", "_copy_to_user",
        "rep_movs_alternative", "rep_stos_alternative",
        "strncpy_from_user", "strnlen_user",
        # Native sleeping locks. Their fast path is fine on any CPU, but
        # their slow path prepares to sleep for the task (task state, wait
        # entries, optimistic spinning on per-CPU queue nodes) before it
        # reaches schedule(); the origin does all of that itself.
        "mutex_lock", "mutex_lock_interruptible", "mutex_lock_killable",
        "mutex_lock_io", "down_read", "down_read_killable",
        "down_read_interruptible", "down_write", "down_write_killable",
        "rt_mutex_lock", "down", "down_interruptible", "down_killable",
        "percpu_down_write", "__percpu_down_read",
        # TLB shootdown and cross-CPU calls. They act on "this CPU" (the
        # executor) and may wait for other CPUs, among them the origin's,
        # which may be waiting with interrupts off for a spin-class lock.
        # flush_tlb_mm_range() itself is "native_flush" (below) unless
        # that list is emptied.
        "flush_tlb_kernel_range", "flush_tlb_multi",
        "native_flush_tlb_multi", "arch_tlbbatch_flush", "flush_tlb_all",
        "smp_call_function_many_cond", "smp_call_function_single",
        "smp_call_function_any", "on_each_cpu_cond_mask",
        "switch_mm", "switch_mm_irqs_off", "leave_mm",
        "__cond_resched", "synchronize_rcu", "synchronize_rcu_expedited",
        # Static call trampoline of the scheduling point below.
        "__SCT__cond_resched",
    ],
    # Static calls whose inline call sites are scheduling points, whatever
    # they are patched to. With preempt=full, cond_resched() sites are
    # patched to `xor %eax,%eax`: nothing to see in the text, and the code
    # relies on preemption at the next preempt_enable() instead. An executor
    # runs the whole session with preemption off, so a loop that stops on
    # need_resched() and retries after cond_resched() never progresses there
    # (zap_pte_range() under a delegated brk() livelocked this way).
    #
    # Such a site ends the copy only when the origin has TIF_NEED_RESCHED
    # set; the origin then takes over there and is scheduled as usual.
    # Otherwise the copy goes on through the patched instruction, as native
    # cond_resched() does when nothing needs to run. (An unconditional exit
    # handed back about half of all brk() shrinks, at the cond_resched() of
    # zap_pmd_range().) A site patched to a real call stays a frontier.
    # Not included:
    # - might_resched (might_sleep(), might_alloc()): nothing waits there for
    #   need_resched to clear, and as a frontier it ended every delegated
    #   mmap() and munmap() at their first slab allocation. With voluntary
    #   preemption its sites call __cond_resched, a frontier by name.
    # - preempt_enable()'s preempt_schedule sites: they are only reached at
    #   preempt count 0, and their thunk calls preempt_schedule.
    "frontier_static_call": ["cond_resched"],
    # need_resched() as the kernel compiles it: the thread_info flags word
    # at offset 0 of the task (THREAD_INFO_IN_TASK) and TIF_NEED_RESCHED
    # (bit 4 of the generic TIF bits). Taken from the live text of
    # zap_pte_range() in 7.0.0-38: mov %gs:current_task,%rax;
    # mov (%rax),%rax; test $0x10,%al.
    "need_resched_offset": 0,
    "need_resched_mask": 0x10,
    "frontier_prefix": [
        "schedule_timeout_", "wait_for_completion", "__get_user_", "__put_user_",
        "copy_user_", "__copy_user_", "kd_jit_", "kd_resume",
    ],
}

# STAC is handled in _decode_one(): guarded (_user_guard()) or a frontier.
_FRONTIER_INSNS = (
    "SWAPGS", "WRMSR", "IRET", "IRETD", "IRETQ", "SYSRET", "SYSRETQ",
    "SYSCALL", "SYSENTER", "SYSEXIT", "SYSEXITQ", "HLT", "INT", "INT1", "INT3",
    "INTO", "UD0", "UD1", "UD2", "UD2B", "WRGSBASE", "WRFSBASE", "RDGSBASE",
    "RDFSBASE", "INVLPG", "INVPCID", "LGDT", "LIDT", "LLDT", "LTR", "RETF",
    "RETFQ", "LCALL", "LJMP", "MWAIT", "MONITOR", "VMLAUNCH", "VMRESUME",
    "VMCALL", "VMMCALL", "XSAVE", "XSAVE64", "XSAVEC", "XSAVEC64", "XSAVEOPT",
    "XSAVEOPT64", "XSAVES", "XSAVES64", "XRSTOR", "XRSTOR64", "XRSTORS",
    "XRSTORS64", "FXSAVE", "FXSAVE64", "FXRSTOR", "FXRSTOR64",
)
FRONTIER_IDS = {getattr(X, "X86_INS_" + n) for n in _FRONTIER_INSNS if hasattr(X, "X86_INS_" + n)}
_SEGMENT_REGS = frozenset(("cs", "ds", "es", "fs", "gs", "ss"))

_SHORT_ONLY = ("JCXZ", "JECXZ", "JRCXZ", "LOOP", "LOOPE", "LOOPNE")
SHORT_ONLY_IDS = {getattr(X, "X86_INS_" + n) for n in _SHORT_ONLY if hasattr(X, "X86_INS_" + n)}

_IND_THUNK = re.compile(r"^__x86_indirect_(?:call_|jump_|its_)?thunk_(r[a-z0-9]+)$")
_RET_THUNK = re.compile(r"return_thunk$")

_REG_NUM = {"rax": 0, "rcx": 1, "rdx": 2, "rbx": 3, "rsp": 4, "rbp": 5, "rsi": 6, "rdi": 7,
            "r8": 8, "r9": 9, "r10": 10, "r11": 11, "r12": 12, "r13": 13, "r14": 14, "r15": 15}

_LEGACY_PREFIXES = frozenset((0x26, 0x2E, 0x36, 0x3E, 0x64, 0x65, 0x66, 0x67, 0xF0, 0xF2, 0xF3))


class TranslationError(Exception):
    pass


# ---- encoding helpers ---------------------------------------------------------

def _s32(value):
    if not -(1 << 31) <= value < (1 << 31):
        raise TranslationError("value %#x does not fit 32 bits" % value)
    return struct.pack("<i", value)


def _rel32(target, end):
    return _s32(target - end)


def _signed(value):
    value &= MASK64
    return value - (1 << 64) if value >> 63 else value


def _fits_simm32(value):
    return -(1 << 31) <= _signed(value) < (1 << 31)


def _simm32(value):
    """imm32 that sign-extends to the 64-bit value."""
    return _s32(_signed(value))


def _gs_abs_modrm(disp):
    """ModRM+SIB+disp32 for an absolute %gs:disp32 operand with reg field 0."""
    return b"\x04\x25" + _simm32(disp)


class Asm:
    """Two-section image builder with late-bound labels.

    Every item has a fixed size, so label addresses are known before any
    byte is produced. The cold section follows the hot one and holds exit
    stubs and landing pads.
    """

    def __init__(self):
        self.sec = ([], [])
        self.labels = {}

    def label(self, name, cold=False):
        self.labels[name] = (int(cold), len(self.sec[int(cold)]))

    def emit(self, size, fn, cold=False):
        self.sec[int(cold)].append((size, fn))

    def raw(self, data, cold=False):
        data = bytes(data)
        self.emit(len(data), lambda pc, labels: data, cold)

    def size(self):
        return sum(size for sec in self.sec for size, _ in sec)

    def link(self, base):
        starts = ([], [])
        pc = base
        for s in (0, 1):
            for size, _ in self.sec[s]:
                starts[s].append(pc)
                pc += size
            starts[s].append(pc)
        labels = {name: starts[s][i] for name, (s, i) in self.labels.items()}
        out = bytearray()
        for s in (0, 1):
            for (size, fn), at in zip(self.sec[s], starts[s]):
                data = fn(at, labels)
                if len(data) != size:
                    raise TranslationError("item at %#x changed size" % at)
                out += data
        return bytes(out), labels


def _loc(addr):
    return "loc_%x" % addr


class Ins:
    __slots__ = ("addr", "size", "raw", "kind", "target", "op", "falls", "depth",
                 "reg", "mem", "patch", "pcpu", "plevel", "pdec", "orig", "guard", "irqguard",
                 "exfix", "exrs", "uguard")

    def __init__(self, addr, raw, depth):
        self.addr = addr
        self.size = len(raw)
        self.raw = raw
        self.kind = "plain"
        self.target = None      # direct branch/call destination
        self.op = 0             # enum kd_op for lock API calls
        self.falls = True       # execution may continue at addr + size
        self.depth = depth
        self.reg = None         # indirect branch through this register number
        self.mem = None         # indirect branch through memory: (prefixes, rex, tail, riprel_target)
        self.patch = None       # (disp_offset, new_target, absolute) for plain instructions
        self.pcpu = False       # derives this CPU's identity (per-CPU base or CPU number)
        self.guard = False      # per-CPU access behind the pinned-origin guard (_pinned_guard)
        self.irqguard = False   # native TLB shootdown behind the origin's interrupt guard
        self.exfix = None       # fixup target: the image carries an exception-table entry (_carried_fixup)
        self.exrs = False       # ... of a user access, with a restart stub (_user_restart())
        self.uguard = None      # "pkru" (rdpkru) or "popf": behind _thread_guard()
        self.plevel = 0         # +1 opens a preempt/IRQ-off region, -1 closes one
        self.orig = None        # native target of a nested-class lock call
        self.pdec = False       # decrements the preempt count (sets ZF at zero)


class Learned:
    """Cumulative runtime knowledge for one site (see kd_daemon.py)."""

    def __init__(self, code=(), ind=None, ret=None):
        self.code = set(code)                   # addresses reached but missing
        self.ind = defaultdict(set)             # branch insn -> targets
        self.ret = defaultdict(set)             # ret insn -> return addresses
        for k, v in (ind or {}).items():
            self.ind[int(k)].update(v)
        for k, v in (ret or {}).items():
            self.ret[int(k)].update(v)

    def to_json(self):
        return {"code": sorted(self.code),
                "ind": {str(k): sorted(v) for k, v in self.ind.items()},
                "ret": {str(k): sorted(v) for k, v in self.ret.items()}}

    @classmethod
    def from_json(cls, data):
        return cls(data.get("code", ()), data.get("ind"), data.get("ret"))


class Translator:
    def __init__(self, kv, info, config=None):
        self.kv = kv
        self.info = info
        self.cfg = dict(DEFAULT_CONFIG)
        self.cfg.update(config or {})
        self.native = set(self.cfg["native"])
        self.skip = set(self.cfg["skip"])
        self.frontier = set(self.cfg["frontier"])
        self.frontier_prefix = tuple(self.cfg["frontier_prefix"])
        self.subst = info.gs_substitutions()
        # Per-CPU spans (_pcpu_spans): reads of these give the executor's CPU
        # identity, and writes to the preempt count open and close regions.
        self.pcpu_src = {a for a in (kv.addr_of.get("this_cpu_off"),
                                     kv.addr_of.get("cpu_number")) if a}
        self.preempt_count = kv.addr_of.get("__preempt_count")
        self.this_cpu_off = kv.addr_of.get("this_cpu_off")
        # Followed by the region analysis, allowed as such (_pcpu_refused).
        self.pcpu_src_all = set(self.pcpu_src)
        self.region_addrs = set()
        self.pcpu_starts = set()
        self.pcpu_far = 0
        self.md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
        self.md.detail = True
        for name in ("pcpu_task", "pcpu_canary", "pcpu_stack_top", "pcpu_root",
                     "pcpu_exit_ip", "pcpu_resume", "pcpu_aux", "pcpu_exit_code",
                     "pcpu_anc"):
            if not _fits_simm32(getattr(info, name)):
                raise TranslationError("kd_cpu is not addressable with a 32-bit %gs displacement")

    # ---- target classification ------------------------------------------------

    def classify(self, target):
        """What a control transfer to `target` means for the copy.

        Returns (class, detail): unlock/acquire (detail = kd_op), nested
        (detail = entry to call instead), native, skip, frontier, ind
        (detail = register number), ret, or code.
        """
        sym = self.info.syms.get(target)
        if sym:
            cls, op, alt = sym
            if cls == KD_SYM_UNLOCK:
                return "unlock", op
            if cls == KD_SYM_ACQUIRE:
                return "acquire", op
            if cls == KD_SYM_NESTED:
                return "nested", alt
            if cls == KD_SYM_LOCAL:
                return "native", 0
        names = self.kv.names(target)
        if getattr(self.info, "pcpu_pinned", 0) and \
                any(n in self.cfg["native_flush"] for n in names):
            return "native_flush", 0
        for name in names:
            if name in self.skip:
                return "skip", 0
            if name in self.frontier or name.startswith(self.frontier_prefix):
                return "frontier", 0
            m = _IND_THUNK.match(name)
            if m and m.group(1) in _REG_NUM:
                return "ind", _REG_NUM[m.group(1)]
            if _RET_THUNK.search(name):
                return "ret", 0
        for name in names:
            if name in self.native:
                return "native", 0
            if name.startswith("kd_"):
                return "frontier", 0
        if not self.kv.in_text(target):
            reg = self._thunk_reg(target)
            if reg is not None:
                return "ind", reg
            return "frontier", 0
        return "code", 0

    def _thunk_reg(self, target):
        """Register of an unnamed indirect-branch thunk at target, or None.

        Modules get their indirect-branch (ITS) thunks in separately
        allocated pages without symbols. Such a thunk is a single
        `jmp *%reg`, so a call or jump to it is an indirect branch through
        that register, which the copy handles like any other.
        """
        try:
            raw = self.kv.read(target, 3)
        except OSError:
            return None
        cs = next(self.md.disasm(raw, target, 1), None)
        if cs is None or cs.id != X.X86_INS_JMP or len(cs.operands) != 1:
            return None
        op = cs.operands[0]
        if op.type != X.X86_OP_REG:
            return None
        return _REG_NUM.get(cs.reg_name(op.reg))

    # ---- decoding -------------------------------------------------------------

    def _decode_one(self, addr, depth, learned):
        try:
            raw = self.kv.read(addr, 15)
        except OSError:
            return None, ()
        cs = next(self.md.disasm(raw, addr, 1), None)
        if cs is None:
            return None, ()
        ins = Ins(addr, bytes(cs.bytes), depth)
        nxt = addr + ins.size
        succs = []

        def frontier():
            ins.kind = "frontier"
            ins.falls = False
            return ins, ()

        # Text that may go away or is unknown stays with the origin, and so
        # does an instruction with a fault fixup (found by its own address),
        # unless the image carries an entry for it (_carried_fixup()).
        if not self.kv.in_text(addr) or cs.id in FRONTIER_IDS:
            return frontier()
        if cs.id == X.X86_INS_STAC:
            if not self._user_access():
                return frontier()
            ins.kind = "stac"           # behind _user_guard()
            return ins, ()
        # The protection keys register is the thread's, like current: the
        # origin's value is not the executor's. Writing it is the origin's to
        # do. Reading it (page table permission checks: pte_access_permitted()
        # in GUP) gives the origin's value only on an executor with the same
        # keys, which the guard in front of a stac already tests (bit 2 of
        # kd_cpu.pinned, kd_user_bits()).
        if cs.id == getattr(X, "X86_INS_WRPKRU", -1) or ins.raw == b"\x0f\x01\xef":
            return frontier()
        if cs.id == getattr(X, "X86_INS_RDPKRU", -1) or ins.raw == b"\x0f\x01\xee":
            if not self._user_access():
                return frontier()
            ins.uguard = "pkru"
        # popfq can set AC without a stac (smap_restore(): "push; popf" after
        # a call inside a user access window). Guarded like a stac when the
        # flags image on the stack has AC, so that AC is never set on an
        # executor that runs another address space or other keys, whatever
        # happened to the section in between.
        if cs.id == getattr(X, "X86_INS_POPFQ", -1) and self._user_access():
            ins.uguard = "popf"
        if self.kv.has_fixup(addr):
            ins.exfix = self._carried_fixup(cs)
            if ins.exfix is None:
                return frontier()
            ins.exrs = self._user_restart() and \
                (self.kv.fixup_entry(addr)[1] & 0xFF) in self._EX_USER
        # A scheduling point, whatever its static call is patched to. Patched
        # to a real call, it is a frontier. Patched to `xor %eax,%eax` or a
        # NOP, it is copied behind a check of the origin's need_resched
        # flag (_resched_point). Neither form has an operand to relocate.
        if addr in self.sched_sites:
            if cs.id == X.X86_INS_CALL or cs.id == X.X86_INS_JMP:
                return frontier()
            if cs.id not in (X.X86_INS_XOR, X.X86_INS_NOP) or self._plain_patch(cs) is not None:
                return frontier()
            ins.kind = "resched_point"
            return ins, ()
        for op in cs.operands:
            # Control, debug and segment registers are the CPU's (a
            # segment selector in kernel mode is what the executor's own
            # task left there).
            if op.type == X.X86_OP_REG and (cs.reg_name(op.reg)[:2] in ("cr", "dr") or
                                            cs.reg_name(op.reg) in _SEGMENT_REGS):
                return frontier()

        ops = cs.operands
        is_call = cs.id == X.X86_INS_CALL
        is_jmp = cs.id == X.X86_INS_JMP

        if is_call or is_jmp:
            ins.falls = False
            if ops and ops[0].type == X.X86_OP_IMM:
                target = ops[0].imm & MASK64
                cls, detail = self.classify(target)
                ins.target = target
                if cls == "frontier":
                    return frontier()
                if cls == "skip":
                    if is_call:
                        ins.kind = "skip"
                        ins.falls = True
                    else:
                        ins.kind = "ret"
                elif cls == "unlock":
                    ins.kind = "unlock_call" if is_call else "unlock_tail"
                    ins.op = detail
                    ins.falls = is_call
                elif cls == "acquire":
                    ins.kind = "acquire_call" if is_call else "acquire_tail"
                    ins.op = detail
                    if is_call:
                        succs.append((nxt, depth))
                elif cls == "native":
                    ins.kind = "native_call" if is_call else "native_tail"
                    ins.falls = is_call
                elif cls == "native_flush":
                    # A TLB shootdown run here (cfg["native_flush"]),
                    # behind the guard for an origin that waits with
                    # interrupts off (_irq_guard()).
                    ins.kind = "native_call" if is_call else "native_tail"
                    ins.falls = is_call
                    ins.irqguard = True
                elif cls == "nested":
                    # A real call, so a contended exit finds its continuation
                    # (the return address in this image) on the stack.
                    ins.kind = "native_call" if is_call else "native_tail"
                    ins.orig = target
                    ins.target = detail
                    ins.falls = is_call
                elif cls == "ret":
                    ins.kind = "ret"
                elif cls == "ind":
                    ins.kind = "ind_call" if is_call else "ind_jmp"
                    ins.reg = detail
                elif is_call:
                    ins.kind = "call"
                    succs.append((nxt, depth))
                    self.call_edges.append((nxt, target))
                    if depth < self.cfg["call_depth"] or target in learned.code:
                        succs.append((target, depth + 1))
                else:
                    ins.kind = "jmp"
                    succs.append((target, depth))
                    self._note_tail(addr, target)
            elif ops and ops[0].type == X.X86_OP_REG:
                reg = _REG_NUM.get(cs.reg_name(ops[0].reg))
                if reg is None:
                    return frontier()
                ins.kind = "ind_call" if is_call else "ind_jmp"
                ins.reg = reg
            elif ops and ops[0].type == X.X86_OP_MEM:
                ins.kind = "ind_call" if is_call else "ind_jmp"
                ins.mem = self._split_mem_branch(cs, ops[0])
                if ins.mem is None:
                    return frontier()
            else:
                return frontier()
            if ins.kind in ("ind_call", "ind_jmp"):
                if is_call:
                    succs.append((nxt, depth))
                for target in learned.ind.get(addr, ()):
                    if self.classify(target)[0] != "code":
                        continue
                    succs.append((target, depth))
                    if is_call:
                        self.call_edges.append((nxt, target))
                    else:
                        self._note_tail(addr, target)
            return ins, succs

        if cs.id in (X.X86_INS_RET, getattr(X, "X86_INS_RETQ", -1)):
            if ops:                 # ret imm16: not produced by the kernel's compilers
                return frontier()
            ins.kind = "ret"
            ins.falls = False
            return ins, ()

        if cs.id in SHORT_ONLY_IDS:
            ins.kind = "jshort"
            ins.target = ops[0].imm & MASK64
            succs.append((ins.target, depth))
            self._note_tail(addr, ins.target)
            return ins, succs

        if cs.group(X.X86_GRP_JUMP) and ops and ops[0].type == X.X86_OP_IMM:
            ins.kind = "jcc"
            ins.target = ops[0].imm & MASK64
            ins.op = self._condition_code(ins.raw)
            succs.append((ins.target, depth))
            self._note_tail(addr, ins.target)
            return ins, succs

        try:
            ins.patch = self._plain_patch(cs)
        except TranslationError:
            # An operand that cannot be relocated: the origin runs this
            # instruction, the rest of the site stays delegable.
            return frontier()
        why = self._pcpu_refused(cs)
        if why:
            self.pcpu_refused.append((addr, why))
            return frontier()
        ins.guard = self._needs_guard(cs)
        self._pcpu_note(cs, ins)
        if ins.exfix is not None and ins.exfix != nxt:
            # The fault path is an edge of the copy: its target is decoded
            # with the rest (or exits to the origin there, _ref()).
            return ins, [(ins.exfix, depth)]
        return ins, ()

    _EX_ZEROPAD = 20
    _EX_USER = (3, 17, 19)      # EX_TYPE_UACCESS, EX_TYPE_IMM_REG, EX_TYPE_UCOPY_LEN

    def _user_access(self):
        return bool(self.cfg["user_access"] and getattr(self.info, "task_pf_off", 0))

    def _user_restart(self):
        """Whether this image's user accesses get restart stubs
        (cfg["user_restart"]): a sleepable-class site, whose section runs
        preemptibly, so that natively a fault on user memory is handled."""
        return bool(self.cfg["user_restart"] and not self._guarded and self._user_access() and
                    getattr(self.info, "abi", 0) >= 9)

    def _carried_fixup(self, cs):
        """The fixup target of an instruction whose exception-table entry the
        image may carry, or None: the instruction is a frontier.

        The kernel decides which types (KD_IOC_FIXUP): their handlers work
        the same on any CPU and for any task. The copy is the instruction
        byte for byte (the kernel checks it at load), so it must have
        nothing to relocate and must not branch.

        EX_TYPE_ZEROPAD (load_unaligned_zeropad()): a word load whose fixup
        is the next instruction; ex_handler_zeropad() decodes the faulting
        one, and the image's fixup label is right after the copy (_plain()).

        The user-access types: loads, stores and copies of user memory and
        futex word atomics. They run with AC set, after the copy's own stac,
        which is guarded (_user_guard()); a fixup lands on the copy of its
        target (an error path, or the next instruction for a copy).
        UACCESS entries without a stac are kernel-address accesses
        (copy_from_kernel_nofault()), the same from any CPU.
        """
        fixup, data, allowed = self.kv.fixup_entry(cs.address)
        if not allowed:
            return None
        kind = data & 0xFF
        if kind == self._EX_ZEROPAD:
            ops = cs.operands
            ok = (self.cfg["zeropad_loads"] and fixup == cs.address + cs.size and
                  cs.id == X.X86_INS_MOV and len(ops) == 2 and
                  ops[0].type == X.X86_OP_REG and ops[1].type == X.X86_OP_MEM and
                  ops[1].size == 8 and ops[1].mem.segment == X.X86_REG_INVALID and
                  ops[1].mem.base != X.X86_REG_RIP)
            return fixup if ok else None
        if kind not in self._EX_USER or not self._user_access():
            return None
        for g in (X.X86_GRP_JUMP, X.X86_GRP_CALL, X.X86_GRP_RET, X.X86_GRP_INT, X.X86_GRP_IRET):
            if cs.group(g):
                return None
        for op in cs.operands:
            if op.type == X.X86_OP_MEM and (op.mem.base == X.X86_REG_RIP or
                                           op.mem.segment != X.X86_REG_INVALID):
                return None
            if op.type == X.X86_OP_REG and cs.reg_name(op.reg) in _SEGMENT_REGS:
                return None
        return fixup

    # Opening and closing a preempt-off or IRQ-off region, for _pcpu_spans().
    _PLEVEL = {X.X86_INS_INC: 1, X.X86_INS_DEC: -1, X.X86_INS_ADD: 1, X.X86_INS_SUB: -1}

    def _pcpu_note(self, cs, ins):
        """Mark per-CPU identity reads and preempt/IRQ region edges."""
        if cs.id == X.X86_INS_CLI:
            ins.plevel = 1
            return
        if cs.id in (X.X86_INS_STI, X.X86_INS_POPF, getattr(X, "X86_INS_POPFQ", -1)):
            ins.plevel = -1
            return
        for i, op in enumerate(cs.operands):
            if op.type != X.X86_OP_MEM or op.mem.segment != X.X86_REG_GS:
                continue
            mem = op.mem
            if mem.base == X.X86_REG_RIP:
                addr = (cs.address + cs.size + mem.disp) & MASK64
            elif mem.base == 0 and mem.index == 0:
                addr = mem.disp & MASK64
            else:
                addr = None         # %gs:(reg): a per-CPU pointer computed at run time
            # Every %gs access of the image, for gs_report(): which per-CPU
            # data a section can touch. Only the three identity variables
            # are redirected to the origin (self.subst); all the rest is the
            # executor's.
            ref = self.gs_refs.setdefault(addr, [0, 0, set()])
            ref[1 if op.access & capstone.CS_AC_WRITE else 0] += 1
            ref[2].add(self.kv.func_of(cs.address))
            if addr is None:
                continue
            if addr in self.pcpu_src and i > 0:
                ins.pcpu = True             # read: source operand
            elif addr == self.preempt_count and i == 0 and cs.id in self._PLEVEL:
                delta = self._PLEVEL[cs.id]
                if cs.id in (X.X86_INS_ADD, X.X86_INS_SUB) and len(cs.operands) > 1 \
                        and cs.operands[1].type == X.X86_OP_IMM and cs.operands[1].imm < 0:
                    delta = -delta
                ins.plevel = delta
                ins.pdec = delta < 0

    @staticmethod
    def _condition_code(raw):
        i = 0
        while raw[i] in _LEGACY_PREFIXES or 0x40 <= raw[i] <= 0x4F:
            i += 1
        if 0x70 <= raw[i] <= 0x7F:
            return raw[i] & 0x0F
        if raw[i] == 0x0F and 0x80 <= raw[i + 1] <= 0x8F:
            return raw[i + 1] & 0x0F
        raise TranslationError("unexpected conditional branch encoding %s" % raw.hex())

    def _plain_patch(self, cs):
        """Displacement fix-up for an instruction that is otherwise copied.

        Returns None, or (disp_offset, target, absolute). `absolute` means
        the displacement is the address itself (%gs:abs32) rather than
        rip-relative.
        """
        for op in cs.operands:
            if op.type != X.X86_OP_MEM:
                continue
            mem = op.mem
            if mem.base == X.X86_REG_RIP:
                target = (cs.address + cs.size + mem.disp) & MASK64
                if mem.segment == X.X86_REG_GS:
                    target = self.subst.get(target, target)
                return self._disp32_offset(cs, mem.disp, "rip-relative"), target, False
            if mem.segment == X.X86_REG_GS and mem.base == 0 and mem.index == 0:
                target = self.subst.get(mem.disp & MASK64)
                if target is not None:
                    return self._disp32_offset(cs, mem.disp, "%gs absolute"), target, True
        return None

    @staticmethod
    def _disp32_offset(cs, disp, what):
        """Offset of the 32-bit displacement of a rip-relative or absolute operand.

        The decoder's own answer is used when it names a disp32 that holds
        `disp`. With an operand-size prefix (for example
        `or %ax, %gs:x(%rip)`) it does not, although the encoding is the
        usual one: in 64-bit mode such an operand always carries a disp32,
        directly behind ModRM (rip-relative) or behind ModRM and SIB
        (absolute). The bytes are checked against `disp` before they are
        trusted.
        """
        enc = cs.encoding
        raw = bytes(cs.bytes)
        want = struct.pack("<i", _signed(disp)) if _fits_simm32(disp) else None
        cands = []
        if enc.disp_size == 4:
            cands.append(enc.disp_offset)
        m = enc.modrm_offset
        if m and want is not None:
            modrm = raw[m]
            if modrm & 0xC7 == 0x05:                    # mod 00, rm 101: disp32 follows
                cands.append(m + 1)
            elif modrm & 0xC7 == 0x04 and m + 1 < len(raw) and raw[m + 1] & 0x07 == 0x05:
                cands.append(m + 2)                     # SIB with no base: disp32 follows
        for off in cands:
            if want is not None and raw[off:off + 4] == want:
                return off
        raise TranslationError("%s operand without a locatable disp32 at %#x" % (what, cs.address))

    @staticmethod
    def _split_mem_branch(cs, op):
        """Pieces of `call/jmp [mem]` needed to re-use its memory operand."""
        enc = cs.encoding
        raw = bytes(cs.bytes)
        m = enc.modrm_offset
        if m < 1 or raw[m - 1] != 0xFF:
            return None
        rex = raw[m - 2] if m >= 2 and 0x40 <= raw[m - 2] <= 0x4F else 0
        npfx = m - 1 - (1 if rex else 0)
        # notrack (3E) and bnd (F2) only make sense on the branch itself.
        prefixes = bytes(b for b in raw[:npfx] if b not in (0x3E, 0xF2))
        tail = raw[m:]          # modrm, sib, disp
        riprel = None
        if op.mem.base == X.X86_REG_RIP:
            riprel = (cs.address + cs.size + op.mem.disp) & MASK64
        return prefixes, rex, tail, riprel

    def _note_tail(self, src, dst):
        a, b = self.kv.func_of(src), self.kv.func_of(dst)
        if a != b:
            self.tail_edges.add((a, b))

    def gs_report(self):
        """The per-CPU data the last image can touch: a list of (symbol,
        class, reads, writes, functions). Class "origin": redirected to the
        origin's value; "cpu": CPU identity or the preempt count, which the
        region analysis follows; "executor": everything else, the
        executor's own copy; "pointer": %gs with a register, a per-CPU
        pointer computed at run time."""
        out = []
        for addr, (rd, wr, funcs) in self.gs_refs.items():
            if addr is None:
                name, cls = "(computed)", "pointer"
            else:
                name = self.kv.data_sym(addr)
                cls = ("origin" if addr in self.subst else
                       "cpu" if addr in self.pcpu_src or addr == self.preempt_count else
                       "executor")
            fn = sorted((self.kv.names(f) or ("%#x" % (f or 0),))[0] for f in funcs)
            out.append((name, cls, rd, wr, fn))
        for addr, (rd, wr, funcs) in self._this_cpu_ptr_refs().items():
            fn = sorted((self.kv.names(f) or ("%#x" % (f or 0),))[0] for f in funcs)
            out.append((self.kv.data_sym(addr), "this_cpu_ptr", rd, wr, fn))
        out.sort(key=lambda t: (t[1], t[0]))
        return out

    def _needs_guard(self, cs):
        """Is `cs` a per-CPU access of the executor's data that a pinned
        origin must not have executed here (cfg["pinned_guard"])?"""
        mode = self.cfg["pinned_guard"]
        if mode == "off" or not getattr(self.info, "pcpu_pinned", 0) or not self._guarded:
            return False
        for op in cs.operands:
            if op.type != X.X86_OP_MEM or op.mem.segment != X.X86_REG_GS:
                continue
            m = op.mem
            if m.base == X.X86_REG_RIP:
                addr = (cs.address + cs.size + m.disp) & MASK64
            elif m.base == 0 and m.index == 0:
                addr = m.disp & MASK64
            else:
                if mode == "all":
                    return True
                continue
            if addr in self.subst or \
                    (self.preempt_count and 0 <= addr - self.preempt_count < 4):
                continue
            if mode == "all" or addr in self.pcpu_src_all:
                return True
        return False

    _FLAGS = ("CF", "PF", "AF", "ZF", "SF", "OF")

    def _flags_live(self, ins):
        """May the flags be read before they are all written again, from
        `ins` on (its own reads included)? Conservative: True when unsure."""
        unknown = set(self._FLAGS)
        a = ins.addr
        for _ in range(16):
            cur = self.ins.get(a)
            if cur is None:
                return True
            cs = next(self.md.disasm(cur.raw, a, 1), None)
            if cs is None or not hasattr(cs, "eflags"):
                return True
            ef = cs.eflags
            for f in self._FLAGS:
                if f in unknown and ef & getattr(X, "X86_EFLAGS_TEST_" + f, 0):
                    return True
            for f in list(unknown):
                for k in ("MODIFY", "RESET", "SET", "UNDEFINED"):
                    if ef & getattr(X, "X86_EFLAGS_%s_%s" % (k, f), 0):
                        unknown.discard(f)
                        break
            if not unknown:
                return False
            if cur.kind != "plain" or not cur.falls:
                return True
            a += cur.size
        return True

    def _pinned_guard(self, ins):
        """testb $1, %gs:kd_cpu.pinned; jnz -> frontier exit at `ins`.
        With live flags, pushfq/popfq around it (no red zone in the kernel)."""
        live = self._flags_live(ins)
        label = "pinned_%x" % ins.addr
        if live:
            self.asm.raw(b"\x9c")                          # pushfq
        self.asm.raw(b"\x65\xf6" + _gs_abs_modrm(self.info.pcpu_pinned) + b"\x01")
        self._jcc(0x5, label)
        if live:
            self.asm.raw(b"\x9d")                          # popfq
        self.asm.label(label, cold=True)
        if live:
            self.asm.raw(b"\x9d", cold=True)
        self._exit(KD_X_FRONTIER | (KD_X_OP_PINNED << 8), ins.addr, cold=True)
        self.guards += 1
        self.guards_pf += live

    def _user_guard(self, ins):
        """In front of a stac: the copy may access user memory only if this
        CPU runs the origin's address space with the origin's protection
        keys (bit 2 of kd_cpu.pinned clear, kd_user_bits()), and if natively,
        too, a fault there would not be handled: the section holds a
        spin-class lock (bit 3) or the origin has page faults disabled
        (task_struct.pagefault_disabled, which the copy's own
        pagefault_disable() raised through the substituted current).
        Otherwise the origin continues at the stac (KD_X_OP_USER). A
        sleepable-class image with restart stubs (_user_restart()) only makes
        the first test.

            testb $4, %gs:pinned;  jnz hb
            testb $8, %gs:pinned;  jnz ok
            push %rax;  mov %gs:task, %rax;  cmpl $0, pf(%rax);  pop %rax
            je hb
          ok:
        With live flags, pushfq/popfq around it. stac only sets AC, so the
        flags are live here when they are after it (from inline assembly,
        which clobbers them, they are not)."""
        nxt = self.ins.get(ins.addr + ins.size)
        live = nxt is None or self._flags_live(nxt)
        hb, ok = "userhb_%x" % ins.addr, "userok_%x" % ins.addr
        pinned = _gs_abs_modrm(self.info.pcpu_pinned)
        if live:
            self.asm.raw(b"\x9c")                          # pushfq
        self.asm.raw(b"\x65\xf6" + pinned + b"\x04")
        self._jcc(0x5, hb)
        if not self._user_restart():
            self.asm.raw(b"\x65\xf6" + pinned + b"\x08")
            self._jcc(0x5, ok)
            self.asm.raw(b"\x50" +                          # push %rax
                         b"\x65\x48\x8b" + _gs_abs_modrm(self.info.pcpu_task) +
                         b"\x83\xb8" + _s32(self.info.task_pf_off) + b"\x00" +
                         b"\x58")                           # pop %rax
            self._jcc(0x4, hb)
        # With restart stubs (_user_restart()) the same address space and
        # keys are enough: whether a fault would be handled natively is
        # decided when one happens (kd_user_fault_restarts()).
        self.asm.label(ok)
        if live:
            self.asm.raw(b"\x9d")                          # popfq
        self.asm.label(hb, cold=True)
        if live:
            self.asm.raw(b"\x9d", cold=True)
        self._exit(KD_X_FRONTIER | (KD_X_OP_USER << 8), ins.addr, cold=True)
        self.user_guards += 1

    def _irq_guard(self, ins):
        """testb $2, %gs:kd_cpu.pinned; jnz -> frontier exit at `ins`: the
        origin waits with interrupts off and could not answer the IPIs of
        the shootdown. The flags are dead at a call."""
        label = "irqg_%x" % ins.addr
        self.asm.raw(b"\x65\xf6" + _gs_abs_modrm(self.info.pcpu_pinned) + b"\x02")
        self._jcc(0x5, label)
        self.asm.label(label, cold=True)
        self._exit(KD_X_FRONTIER, ins.addr, cold=True)
        self.native_flushes += 1

    def _pcpu_allowed(self, addr):
        name = self.kv.data_sym(addr).split("+")[0]
        ok = any(fnmatch.fnmatchcase(name, p) for p in self.cfg["pcpu_allow"]) and \
            not any(fnmatch.fnmatchcase(name, p) for p in self.cfg["pcpu_deny"])
        return ok, name

    def _pcpu_refused(self, cs):
        """Why the copy must not execute `cs`, a per-CPU access to a
        variable on cfg["pcpu_deny"] (or off cfg["pcpu_allow"]), or None."""
        unknown = self.cfg["pcpu_unknown"] != "allow"
        for op in cs.operands:
            if op.type != X.X86_OP_MEM or op.mem.segment != X.X86_REG_GS:
                continue
            m = op.mem
            if m.base == X.X86_REG_RIP:
                addr = (cs.address + cs.size + m.disp) & MASK64
            elif m.base == 0 and m.index == 0:
                addr = m.disp & MASK64
            else:
                if unknown:
                    return "per-CPU access through a register"
                continue
            if addr in self.subst or addr in self.pcpu_src_all or \
                    (self.preempt_count and 0 <= addr - self.preempt_count < 4):
                if addr != self.this_cpu_off:
                    continue
                var = self._this_cpu_var(cs)
                if var is None:
                    if unknown:
                        return "this_cpu_ptr() of an unknown variable"
                    continue
                addr = var
            ok, name = self._pcpu_allowed(addr)
            if not ok:
                return "per-CPU variable %s not allowed" % name
        return None

    def _this_cpu_var(self, cs):
        """The variable a `mov %gs:this_cpu_off, R` is combined with within
        the next few instructions, or None (see _this_cpu_ptr_refs())."""
        if cs.id != X.X86_INS_MOV or len(cs.operands) != 2 or \
                cs.operands[0].type != X.X86_OP_REG:
            return None
        reg, a = cs.operands[0].reg, cs.address + cs.size
        for _ in range(8):
            try:
                c = next(self.md.disasm(self.kv.read(a, 15), a, 1), None)
            except OSError:
                return None
            if c is None:
                return None
            for k, op in enumerate(c.operands):
                if op.type == X.X86_OP_MEM and (op.mem.base == reg or op.mem.index == reg) \
                        and op.mem.disp and op.mem.segment != X.X86_REG_GS:
                    return op.mem.disp & MASK64
            if c.id == X.X86_INS_ADD and len(c.operands) == 2 and \
                    c.operands[0].type == X.X86_OP_REG and c.operands[0].reg == reg and \
                    c.operands[1].type == X.X86_OP_IMM:
                return c.operands[1].imm & MASK64
            if c.group(X.X86_GRP_JUMP) or c.group(X.X86_GRP_CALL) or c.group(X.X86_GRP_RET):
                return None
            if c.operands and c.operands[0].type == X.X86_OP_REG and c.operands[0].reg == reg:
                return None
            a += c.size
        return None

    def _this_cpu_ptr_refs(self):
        """this_cpu_ptr() uses: after `mov %gs:this_cpu_off, R`, the
        per-CPU variable R is combined with within the next few
        instructions (`add $var, R`, `lea var(R)`, or a memory operand
        `var(R)`). Report only: symbol address -> [reads, writes,
        functions], where reads/writes count the memory operands found."""
        off = self.kv.addr_of.get("this_cpu_off")
        out = {}
        if not off:
            return out
        addrs = sorted(self.ins)
        for i, a in enumerate(addrs):
            cs = next(self.md.disasm(self.ins[a].raw, a, 1), None)
            if cs is None or cs.id != X.X86_INS_MOV or len(cs.operands) != 2:
                continue
            dst, src = cs.operands
            if dst.type != X.X86_OP_REG or src.type != X.X86_OP_MEM or \
                    src.mem.segment != X.X86_REG_GS:
                continue
            m = src.mem
            t = (cs.address + cs.size + m.disp) & MASK64 if m.base == X.X86_REG_RIP else \
                (m.disp & MASK64 if m.base == 0 and m.index == 0 else None)
            if t != off:
                continue
            reg, nxt = dst.reg, a + cs.size
            for b in addrs[i + 1:i + 9]:
                if b != nxt:
                    break
                c = next(self.md.disasm(self.ins[b].raw, b, 1), None)
                if c is None:
                    break
                nxt = b + c.size
                hit = None
                for k, op in enumerate(c.operands):
                    if op.type == X.X86_OP_MEM and (op.mem.base == reg or op.mem.index == reg) \
                            and op.mem.disp:
                        hit = (op.mem.disp & MASK64, k == 0 and c.id != X.X86_INS_LEA)
                if hit is None and c.id == X.X86_INS_ADD and len(c.operands) == 2 and \
                        c.operands[0].type == X.X86_OP_REG and c.operands[0].reg == reg and \
                        c.operands[1].type == X.X86_OP_IMM:
                    hit = (c.operands[1].imm & MASK64, False)
                if hit:
                    ref = out.setdefault(hit[0], [0, 0, set()])
                    ref[1 if hit[1] else 0] += 1
                    ref[2].add(self.kv.func_of(b))
                    break
                if c.group(X.X86_GRP_JUMP) or c.group(X.X86_GRP_CALL) or c.group(X.X86_GRP_RET):
                    break
                if c.operands and c.operands[0].type == X.X86_OP_REG and c.operands[0].reg == reg:
                    break       # R overwritten
        return out

    def _decode(self, site, learned):
        self.ins = {}
        self.gs_refs = {}           # address or None -> [reads, writes, functions]
        self.pcpu_refused = []      # (address, why): per-CPU accesses made frontiers
        # A sleepable-class site (mutex, rwsem writer) is never called pinned
        # (kd_regs.pinned stays 0), and a continuation inside a per-CPU
        # region does not move to another executor (_span_nested: nested
        # lock calls there wait in place): its image needs no guards.
        raw = self.kv.read(site - 5, 5)
        callee = (site + int.from_bytes(raw[1:], "little", signed=True)) & MASK64
        self._guarded = not (raw[0] == 0xE8 and
                             self.info.syms.get(callee, (0,))[0] == KD_SYM_ACQUIRE)
        # Per build: the view is synchronised before each one.
        self.sched_sites = set()
        for name in self.cfg["frontier_static_call"]:
            self.sched_sites |= self.kv.static_call_sites(name)
        self.call_edges = []        # (return address, callee)
        self.tail_edges = set()     # (function, function it jumps into)
        # work is a stack: the site goes on last so that its own code is
        # decoded first. Learned addresses start again at depth 0 and can
        # each pull in thousands of instructions; taken first, they used up
        # the budget before the site was reached, and the build failed.
        work = [(a, 0) for a in learned.code]
        for targets in learned.ret.values():
            work += [(a, 0) for a in targets]
        work.append((site, 0))
        budget = self.cfg["max_insns"]
        while work:
            addr, depth = work.pop()
            while addr not in self.ins and len(self.ins) < budget:
                ins, succs = self._decode_one(addr, depth, learned)
                if ins is None:
                    break
                self.ins[addr] = ins
                work.extend(succs)
                if not ins.falls:
                    break
                addr += ins.size
        if site not in self.ins:
            raise TranslationError("cannot decode site %#x" % site)

    def _return_sites(self, learned):
        """Function -> return addresses its ret instructions may see."""
        sites = defaultdict(set)
        func_of = self.kv.func_of
        for ret_addr, callee in self.call_edges:
            sites[func_of(callee)].add(ret_addr)
        for ret_ip, targets in learned.ret.items():
            sites[func_of(ret_ip)].update(targets)
        # A function entered by a jump returns to the jumping function's callers.
        changed = True
        while changed:
            changed = False
            for src, dst in self.tail_edges:
                before = len(sites[dst])
                sites[dst] |= sites[src]
                changed |= len(sites[dst]) != before
        return sites

    # ---- per-CPU spans ----------------------------------------------------------
    #
    # The copy runs on the executor's CPU. Code that derives this CPU's
    # identity (this_cpu_ptr() reads this_cpu_off, smp_processor_id() reads
    # cpu_number) relies on it until it re-enables preemption or interrupts:
    # it keeps the pointer or number in registers, and a local lock
    # (local_trylock_t) marks its acquisition in this CPU's memory and is
    # released through a pointer derived again. Any exit in between moves the
    # rest of the region to another CPU: a handback to the origin's, or a
    # published nested acquisition to another combiner's. The region then
    # works on the executor's per-CPU data from that CPU, and a local lock
    # is released on the wrong CPU and stays taken on the executor's for
    # the rest of the boot (memcg's obj_stock on 57 of 64 CPUs after a
    # delegated brk1 run, bench/results/kdclaude/appgrid-20261118-64cpu/).
    #
    # So an identity read whose region (to the matching preempt or IRQ
    # re-enable, through calls) can exit becomes a frontier: the origin
    # derives its own identity there. Callees inside a region are decoded
    # whatever their depth, so learned regions do not exit through misses.
    # Not exits: native helpers; nested lock acquisitions, which inside a
    # region call the native lock function instead of its *_jit entry, so
    # that a contended one waits here (kd_cpu.busy keeps the executor from
    # publishing, kd_can_offer()) instead of continuing on another
    # combiner; and spin-class releases, since whether one releases the
    # root is only known at run time (kd_exec_one() counts a completion
    # inside a region the section opened, done_in_region).

    _SPIN_RELEASE_OPS = frozenset((1, 2, 3, 4))     # KD_OP_UNLOCK .. KD_OP_UNLOCK_BH
    _FLOW = frozenset(("plain", "stac", "skip", "native_call", "jmp", "jcc", "jshort", "call", "ret"))
    _SPAN_STEPS = 200000
    _LEVEL_SAT = 4

    def _ensure(self, addr, learned):
        """The instruction at addr, decoding it now if needed (None: cannot)."""
        ins = self.ins.get(addr)
        if ins is None and len(self.ins) < self.cfg["max_insns"]:
            ins, _succs = self._decode_one(addr, 0, learned)
            if ins is not None:
                self.ins[addr] = ins
                if ins.plevel > 0:
                    self._open_funcs.add(self.kv.func_of(addr))
        return ins

    def _callers(self, func, seen=None):
        """Return addresses in this image of the calls that reach `func`,
        directly or through sibling calls."""
        seen = seen if seen is not None else set()
        if func in seen:
            return set()
        seen.add(func)
        out = {nxt for nxt, t in self.call_edges if self.kv.func_of(t) == func}
        for a, b in self.tail_edges:
            if b == func:
                out |= self._callers(a, seen)
        return out

    def _span_exit(self, start, learned):
        """Why the region begun at `start` may exit, or None if it cannot.

        Levels count from the identity read. The walk is interprocedural
        through summaries (_span_callee): a callee returns at the level it
        was called at, so what a callee does for a region depends only on
        the level it is entered at and on its depth. Whether a callee
        releases the region is often decided by a result the walk does not
        follow (a failed local_trylock() returns early); summing both
        branches would leave regions open on paths that cannot run. This
        only keeps more code inside a region. Inside a callee, a region
        that closes does not end the walk (the callee may take it again and
        return with it, as the slab sheaf helpers do), but exits and calls
        are not followed while it is closed. In the read's own function a
        close ends the path, and its return continues in its callers
        (_span_return).

        Exits found within "pcpu_near_depth" calls of the read make the
        region a frontier; deeper ones are counted as far exits and left in
        the copy, flagged KD_X_REGION.
        """
        return self._span_frame(start, 0, 0, learned, top=True)

    def _span_callee(self, entry, level, depth, learned):
        """Summary of a callee for a region: (why, far, addrs, nested)."""
        key = (entry, min(level, 2), depth)
        memo = self._span_memo
        if key in memo:
            return memo[key] or (None, 0, frozenset(), frozenset())   # recursion
        memo[key] = None
        saved = self._span_addrs, self._span_nested, self._span_far
        self._span_addrs, self._span_nested, self._span_far = set(), set(), 0
        why = self._span_frame(entry, level, depth, learned, top=False)
        out = (why, self._span_far, frozenset(self._span_addrs), frozenset(self._span_nested))
        self._span_addrs, self._span_nested, self._span_far = saved
        memo[key] = out
        return out

    def _span_frame(self, start, level0, depth, learned, top):
        """Walk one function frame from `start`. Returns a near exit's
        reason or None; far exits, region addresses and nested lock calls
        go to self._span_far, _span_addrs and _span_nested."""
        near = self.cfg["pcpu_near_depth"]
        seen = set()
        work = [(start, level0)]

        def push(addr, level):
            if (addr, level) not in seen:
                seen.add((addr, level))
                work.append((addr, level))

        def exit_(why):
            if near is not None and depth > near:
                self._span_far += 1
                return None
            return why

        steps = 0
        while work:
            addr, level = work.pop()
            steps += 1
            if steps > self._SPAN_STEPS:
                return "region too long"
            ins = self._ensure(addr, learned)
            if ins is None:
                self._span_addrs.add(addr)      # its miss exit is in the region
                why = exit_("undecodable code at %#x" % addr)
                if why:
                    return why
                continue
            if level < self._LEVEL_SAT:
                # Above _LEVEL_SAT nesting the level saturates and stays
                # (a loop that takes a region per pass, against a release
                # the walk does not pair with it): the region stays open.
                level = min(level + ins.plevel + self._lock_level(ins), self._LEVEL_SAT)
            if level < 0 and top:
                continue                # the region ends on this path
            if level >= 0:
                self._span_addrs.add(addr)
            kind, nxt = ins.kind, addr + ins.size
            if level < 0 and kind not in self._FLOW:
                # Closed inside a callee: an exit here moves nothing (the
                # origin takes the region again itself if the rest does).
                continue
            if ins.orig is not None:
                self._span_nested.add(addr)
            if ins.pdec:
                # preempt_enable(): the decrement, then je/jne on reaching
                # zero to preempt_schedule(). In the copy the count holds
                # the executor's KD_EXEC_PIN (kd_exec_one()) and never
                # reaches zero: only the other branch is taken.
                j = self._ensure(nxt, learned)
                if j is not None and j.kind == "jcc" and j.op in (4, 5):
                    push(j.addr + j.size if j.op == 4 else j.target, level)
                    continue
            if kind == "plain" and ins.exrs:
                # A fault here may hand the section back (the restart stub).
                why = exit_("user access at %#x" % addr)
                if why:
                    return why
            if kind == "plain" and ins.exfix is not None and ins.exfix != nxt:
                push(ins.exfix, level)          # the fault path (_carried_fixup())
            if kind in ("plain", "stac", "skip", "native_call") or \
                    (kind == "unlock_call" and ins.op in self._SPIN_RELEASE_OPS):
                push(nxt, level)
            elif kind == "jmp":
                push(ins.target, level)
            elif kind in ("jcc", "jshort"):
                taken = fall = level
                if level > 0 and kind == "jcc":
                    taken, fall = self._restore_skip(ins, level, learned)
                push(ins.target, taken)
                push(nxt, fall)
            elif kind == "call" and (level < 0 or self._report_call(ins.target) or
                                     self._resched_call(ins.target)):
                # Closed (a callee's own region is its business), a report
                # (_REPORT) or preempt_schedule() (_resched_call()).
                push(nxt, level)
            elif kind == "call":
                why = self._span_call(ins.target, level, depth, learned)
                if why:
                    return why
                push(nxt, level)
            elif kind == "frontier" and (self._noreturn_call(ins) or self._trap(ins) == "bug"):
                continue                # never comes back: nothing to move
            elif kind == "frontier" and self._trap(ins) == "warn":
                push(self._ud1_end(addr), level)            # WARN: see _REPORT
            elif kind == "frontier" and self._call_target(ins) is not None and \
                    (self._report_call(self._call_target(ins)) or
                     self._resched_call(self._call_target(ins))):
                push(nxt, level)
            elif kind in ("ind_call", "ind_jmp") and not self.cfg["pcpu_ind_exits"]:
                why = self._span_indirect(ins, level, depth, learned, push, exit_, top)
                if why:
                    return why
            elif kind in ("ret", "native_tail") or \
                    (kind == "unlock_tail" and ins.op in self._SPIN_RELEASE_OPS):
                # A sibling call returns where a ret would.
                if not top:
                    continue            # back to the caller, at its level
                why = self._span_return(addr, level, push)
                if why:
                    why = exit_(why)
                    if why:
                        return why
            else:
                why = exit_("%s at %#x" % (kind, addr))
                if why:
                    return why
        return None

    def _span_call(self, target, level, depth, learned):
        """A direct call inside a region: merge the callee's summary."""
        if depth + 1 > self.cfg["pcpu_walk_depth"]:
            # Below the walk: a far part of the region. Its entry is marked
            # so that a miss there carries KD_X_REGION.
            self._span_addrs.add(target)
            if self.cfg["pcpu_near_depth"] is None:
                return "calls nested too deeply at %#x" % target
            return None
        why, far, addrs, nested = self._span_callee(target, level, depth + 1, learned)
        self._span_far += far
        self._span_addrs |= addrs
        self._span_nested |= nested
        if why:
            names = self.kv.names(target)
            why = "%s > %s" % (names[0] if names else "%#x" % target, why)
        return why

    # Frontier calls that do not return (the stack check's failure panics).
    _NORETURN = frozenset(("__stack_chk_fail",))

    # Reporting paths: printk and the UBSAN handlers run only when the
    # kernel reports a problem, and walking into them (deep, recursive)
    # would turn every region with a WARN or a UBSAN check into a frontier.
    # The walk steps over these calls. Limit: a handback inside a report
    # can still move the rest of a region to the origin's CPU.
    _REPORT = ("_printk", "vprintk", "__warn_printk", "__ubsan_handle_", "__SCT__WARN_trap",
               "bad_page", "add_taint", "refcount_warn_saturate", "kfence_report_error",
               "slab_out_of_memory", "warn_alloc", "dump_stack")

    _IRQ_RELEASE_OPS = frozenset((2, 3, 4))     # KD_OP_UNLOCK_IRQ, _IRQRESTORE, _BH

    def _lock_level(self, ins):
        """The region a lock call opens or closes inside the call: the
        _irq, _irqsave and _bh acquisitions disable interrupts or softirqs,
        and their releases enable them again (spin_unlock_irqrestore()
        closes a local_irq_save() region the same way)."""
        if ins.kind in ("unlock_call", "unlock_tail"):
            return -1 if ins.op in self._IRQ_RELEASE_OPS else 0
        if ins.kind not in ("native_call", "native_tail"):
            return 0
        # Native lock functions (raw spinlocks), or a nested lock call.
        for n in self.kv.names(ins.orig if ins.orig is not None else ins.target):
            if "lock" not in n:
                continue
            if n.endswith(("_unlock_irqrestore", "_unlock_irq", "_unlock_bh")):
                return -1
            if n.endswith(("_lock_irqsave", "_lock_irq", "_lock_bh")) and "trylock" not in n:
                return 1
        return 0

    def _resched_call(self, target):
        """preempt_enable() calls preempt_schedule() when the count reaches
        zero, which in the copy it never does (KD_EXEC_PIN, kd_exec_one()):
        such a call is not reached. The compiler often tests the zero flag
        of the decrement later, through a register, so the call is
        recognised by its target (the function, its thunks and the static
        call trampolines of PREEMPT_DYNAMIC)."""
        return any(n.startswith(("preempt_schedule", "__SCT__preempt_schedule"))
                   for n in self.kv.names(target))

    def _report_call(self, target):
        return any(n.startswith(self._REPORT) for n in self.kv.names(target))

    def _span_indirect(self, ins, level, depth, learned, push, exit_, top):
        """Walk an indirect branch through its learned targets ("pcpu_ind_exits")."""
        is_call = ins.kind == "ind_call"
        nxt = ins.addr + ins.size
        for target in learned.ind.get(ins.addr, ()):
            cls, _ = self.classify(target)
            if cls == "code" and is_call:
                why = self._span_call(target, level, depth, learned)
                if why:
                    return why
            elif cls == "code":
                push(target, level)
            elif cls == "native" and not is_call and top:
                why = self._span_return(ins.addr, level, push)
                if why and exit_(why):
                    return why
            elif cls not in ("native", "skip"):
                why = exit_("%s through %s at %#x" % (cls, ins.kind, ins.addr))
                if why:
                    return why
        if is_call:
            push(nxt, level)            # an unknown target: a run-time exit
        return None

    @staticmethod
    def _trap(ins):
        """'warn' for the ud1 a WARN site is patched to (it reports and goes
        on), 'bug' for ud2 (BUG: does not return), else None."""
        raw = ins.raw
        i = 0
        while i < len(raw) and (raw[i] in _LEGACY_PREFIXES or 0x40 <= raw[i] <= 0x4F):
            i += 1
        if raw[i:i + 2] == b"\x0f\xb9":
            return "warn"
        if raw[i:i + 2] == b"\x0f\x0b":
            return "bug"
        return None

    def _ud1_end(self, addr):
        """End of the ud1 at addr. ud1 has a ModRM byte, which the decoder
        leaves out (the kernel's WARN is 67 48 0f b9 3a)."""
        raw = self.kv.read(addr, 16)
        i = 0
        while raw[i] in _LEGACY_PREFIXES or 0x40 <= raw[i] <= 0x4F:
            i += 1
        i += 2                      # 0f b9
        modrm = raw[i]
        i += 1
        mod, rm = modrm >> 6, modrm & 7
        if mod != 3 and rm == 4:    # SIB
            sib = raw[i]
            i += 1
            if mod == 0 and (sib & 7) == 5:
                i += 4
        if mod == 1:
            i += 1
        elif mod == 2 or (mod == 0 and rm == 5):
            i += 4
        return addr + i

    @staticmethod
    def _call_target(ins):
        """Target of a direct call rel32, or None."""
        if ins.raw[:1] != b"\xe8" or ins.size != 5:
            return None
        return (ins.addr + 5 + int.from_bytes(ins.raw[1:5], "little", signed=True)) & MASK64

    def _noreturn_call(self, ins):
        target = self._call_target(ins)
        return target is not None and any(n in self._NORETURN for n in self.kv.names(target))

    def _span_return(self, addr, level, push):
        """The function containing `addr` returns with the region open (as
        far as the walk knows). Returns why that is an exit, or None after
        queueing where the walk goes on."""
        func = self.kv.func_of(addr)
        if func in self._open_funcs:
            return None             # it opened the region: closed by now
        if func == self._root_func:
            # The site's own function. A sleepable-class section runs with
            # preemption on: no region is open here, and the read did not
            # rely on staying on this CPU. A spin-class section is one.
            return None if self._sleepable else \
                "region continues past the section at %#x" % addr
        callers = self._callers(func)
        if not callers:
            return "region continues past the return at %#x" % addr
        for nxt in callers:
            push(nxt, level)
        return None

    def _is_sti(self, addr, learned):
        ins = self._ensure(addr, learned)
        return ins is not None and ins.raw == b"\xfb", ins

    def _restore_skip(self, ins, level, learned):
        """local_irq_restore() enables interrupts only if the saved flags
        had them on: a branch around sti. The path that skips it leaves
        the region as well (levels for the taken and fall-through paths)."""
        nxt = ins.addr + ins.size
        sti, s_ins = self._is_sti(nxt, learned)
        if sti and ins.target == nxt + 1:
            return level - 1, level           # jcc over the sti that follows
        sti, s_ins = self._is_sti(ins.target, learned)
        if sti:
            back = self._ensure(ins.target + 1, learned)
            if back is not None and back.kind == "jmp" and back.target == nxt:
                return level, level - 1       # sti out of line, then back
        return level, level

    def _pcpu_spans(self, learned):
        """Turn identity reads whose region may exit into frontiers, and
        make the nested lock calls of the other regions wait in place."""
        out = []
        done = set()
        self.region_addrs = set()       # instructions inside walked regions
        self.pcpu_far = 0               # far exits left in the copy (KD_X_REGION)
        self._open_funcs = {self.kv.func_of(a) for a, ins in self.ins.items() if ins.plevel > 0}
        self._root_func = self.kv.func_of(self.site)
        raw = self.kv.read(self.site - 5, 5)
        callee = (self.site + int.from_bytes(raw[1:], "little", signed=True)) & MASK64
        self._sleepable = raw[0] == 0xE8 and \
            self.info.syms.get(callee, (0,))[0] == KD_SYM_ACQUIRE
        # A new frontier is an exit for the regions that contain it, and a
        # walk decodes callees that can hold identity reads of their own:
        # repeat until no region changes and no new read turned up.
        changed = True
        walked = set()
        while changed:
            changed = False
            nested, regions, far = set(), set(), 0
            self._span_memo = {}        # callee summaries; frontiers changed
            reads = sorted(a for a, ins in self.ins.items() if ins.pcpu)
            walked |= set(reads)
            for addr in reads:
                if addr in done:
                    continue
                self._span_nested = set()
                self._span_addrs = set()
                self._span_far = 0
                why = self._span_exit(addr, learned)
                if why:
                    ins = self.ins[addr]
                    ins.kind = "frontier"
                    ins.falls = False
                    out.append((addr, why))
                    done.add(addr)
                    changed = True
                    continue
                nested |= self._span_nested
                regions |= self._span_addrs
                far += self._span_far
            if any(ins.pcpu and a not in walked for a, ins in self.ins.items()):
                changed = True
        for a in nested:
            ins = self.ins[a]
            ins.target = ins.orig
            ins.orig = None
        self.region_addrs = regions
        self.pcpu_starts = done
        self.pcpu_far = far
        return out

    # ---- emission -------------------------------------------------------------

    def _ref(self, addr):
        """Label for source address `addr`; an exit stub if it was not copied."""
        if addr in self.ins:
            return _loc(addr)
        self.missing.add(addr)
        return "miss_%x" % addr

    def _jmp(self, label, cold=False):
        self.asm.emit(5, lambda pc, L: b"\xe9" + _rel32(L[label], pc + 5), cold)

    def _jcc(self, cc, label, cold=False):
        self.asm.emit(6, lambda pc, L: bytes((0x0F, 0x80 | cc)) + _rel32(L[label], pc + 6), cold)

    def _call_native(self, target, cold=False):
        self.asm.emit(5, lambda pc, L: b"\xe8" + _rel32(target, pc + 5), cold)

    def _push_ret(self, ret_addr, cold=False):
        """Push the source return address, as the original call would."""
        if _fits_simm32(ret_addr):
            self.asm.raw(b"\x68" + _simm32(ret_addr), cold)
        else:
            # sub rsp,8 ; mov dword [rsp],lo ; mov dword [rsp+4],hi (flags are dead at a call)
            lo, hi = ret_addr & 0xFFFFFFFF, (ret_addr >> 32) & 0xFFFFFFFF
            self.asm.raw(b"\x48\x83\xec\x08" + b"\xc7\x04\x24" + struct.pack("<I", lo) +
                         b"\xc7\x44\x24\x04" + struct.pack("<I", hi), cold)

    def _exit(self, code, ip, resume=None, cold=False, aux=None):
        """Exit stub: record why and where, then leave through kd_jit_exit.

        Uses only mov, so the source program's flags reach the packet.
        """
        info = self.info
        target = info.jit_exit
        if ip in self.region_addrs and ip not in self.pcpu_starts:
            # A region start that became a frontier hands back before its
            # own region: not flagged (its own increment raises the count).
            code |= KD_X_REGION         # see _pcpu_spans(), hb_region
        if aux is not None:
            # mov qword gs:[aux], simm32
            self.asm.raw(b"\x65\x48\xc7" + _gs_abs_modrm(info.pcpu_aux) + _simm32(aux), cold)
        # mov qword gs:[exit_ip], simm32(ip)
        self.asm.raw(b"\x65\x48\xc7" + _gs_abs_modrm(info.pcpu_exit_ip) + _simm32(ip), cold)
        if resume is not None:
            head = b"\x65\x48\xc7" + _gs_abs_modrm(info.pcpu_resume)
            self.asm.emit(len(head) + 4, lambda pc, L: head + _simm32(L[resume]), cold)
        # mov dword gs:[exit_code], imm32
        self.asm.raw(b"\x65\xc7" + _gs_abs_modrm(info.pcpu_exit_code) + struct.pack("<I", code), cold)
        self.asm.emit(5, lambda pc, L: b"\xe9" + _rel32(target, pc + 5), cold)

    def _resched_point(self, ins):
        """A cond_resched() site: hand back if the origin should reschedule.

            mov  rax, gs:[task]          ; the origin's task (redirected current)
            test byte [rax+off], mask    ; its TIF_NEED_RESCHED
            jnz  -> frontier exit at the site
            <the site's own xor/nop>

        The site stands for a call, so rax and the flags are dead there, and
        the site's xor sets both again. The origin resumes at the site and
        runs natively from there with preemption enabled.
        """
        off = self.cfg["need_resched_offset"]
        mask = self.cfg["need_resched_mask"]
        if not (0 <= off < 128 and 0 < mask < 256):
            raise TranslationError("need_resched check needs disp8 and imm8")
        # mov rax, qword gs:[task]
        self.asm.raw(b"\x65\x48\x8b" + _gs_abs_modrm(self.info.pcpu_task))
        # test byte [rax+disp8], imm8
        self.asm.raw(bytes((0xF6, 0x40, off, mask)))
        label = "resched_%x" % ins.addr
        self._jcc(0x5, label)
        self.asm.label(label, cold=True)
        self._exit(KD_X_FRONTIER, ins.addr, cold=True)
        self.asm.raw(ins.raw)

    def _root_check(self, ins, tail):
        """Guards in front of a release call.

            cmp rdi, gs:[root]   ; je  -> exit: this level's section is complete
            cmp dword gs:[anc],0 ; jne -> exit: nested run, executor decides
                                           whether rdi is an outer session root
        Otherwise the release is an ordinary native call.
        """
        flags = (ins.op << 8) | (KD_X_TAIL if tail else 0)
        resume = None if tail else self._ref(ins.addr + ins.size)

        label = "unlock_%x" % ins.addr
        self.asm.raw(b"\x65\x48\x3b\x3c\x25" + _simm32(self.info.pcpu_root))
        self._jcc(0x4, label)
        self.asm.label(label, cold=True)
        self._exit(KD_X_UNLOCK | flags, ins.addr, resume=resume, cold=True)

        label = "unlockanc_%x" % ins.addr
        self.asm.raw(b"\x65\x83\x3c\x25" + _simm32(self.info.pcpu_anc) + b"\x00")
        self._jcc(0x5, label)
        self.asm.label(label, cold=True)
        self._exit(KD_X_UNLOCK_ANC | flags, ins.addr, resume=resume, cold=True,
                   aux=ins.target)

    def _ret_chain(self, ins, cold=False):
        """Return: dispatch on the source return address on top of the stack."""
        for target in sorted(self.ret_sites.get(self.kv.func_of(ins.addr), ())):
            if not _fits_simm32(target):
                continue
            self.ret_pads.add(target)
            # cmp qword [rsp], simm32
            self.asm.raw(b"\x48\x81\x3c\x24" + _simm32(target), cold)
            self._jcc(0x4, "retpad_%x" % target, cold)
        self._exit(KD_X_MISS_RET, ins.addr, cold=cold)

    def _mem_form(self, ins, opcode, reg_field, rex_w, imm):
        """Re-encode the memory operand of an indirect branch under another opcode."""
        prefixes, rex, tail, riprel = ins.mem
        new_rex = (0x48 if rex_w else 0x40) | (rex & 0x3)
        head = prefixes + (bytes((new_rex,)) if new_rex != 0x40 else b"") + bytes((opcode,))
        modrm = bytes(((tail[0] & 0xC7) | (reg_field << 3),))
        size = len(head) + len(tail) + len(imm)
        if riprel is None:
            data = head + modrm + tail[1:] + imm
            return size, lambda pc, L: data
        fixed = head + modrm + tail[1:-4]
        return size, lambda pc, L: fixed + _rel32(riprel, pc + size) + imm

    def _ind_compare(self, ins, target):
        if ins.reg is not None:
            n = ins.reg
            self.asm.raw(bytes((0x48 | (n >> 3), 0x81, 0xF8 | (n & 7))) + _simm32(target))
        else:
            self.asm.emit(*self._mem_form(ins, 0x81, 7, True, _simm32(target)))

    def _ind_capture(self, ins):
        """Store the unknown branch target in kd_cpu.aux for the learning report."""
        aux = self.info.pcpu_aux
        if ins.reg is not None:
            n = ins.reg
            # mov gs:[aux], reg
            self.asm.raw(bytes((0x65, 0x48 | ((n >> 3) << 2), 0x89, 0x04 | ((n & 7) << 3), 0x25)) +
                         _simm32(aux), cold=True)
        else:
            # push qword [mem] ; pop qword gs:[aux]
            self.asm.emit(*self._mem_form(ins, 0xFF, 6, False, b""), cold=True)
            self.asm.raw(b"\x65\x8f" + _gs_abs_modrm(aux), cold=True)

    def _indirect(self, ins, learned):
        is_call = ins.kind == "ind_call"
        nxt = ins.addr + ins.size
        for target in sorted(learned.ind.get(ins.addr, ())):
            if not _fits_simm32(target):
                continue
            cls, _ = self.classify(target)
            self._ind_compare(ins, target)
            if cls == "code" and not is_call:
                self._jcc(0x4, self._ref(target))
                continue
            pad = "ind_%x_%x" % (ins.addr, target)
            self._jcc(0x4, pad)
            self.asm.label(pad, cold=True)
            if cls == "code":
                self._push_ret(nxt, cold=True)
                self._jmp(self._ref(target), cold=True)
            elif cls == "native":
                self._call_native(target, cold=True)
                if is_call:
                    self._jmp(self._ref(nxt), cold=True)
                else:
                    self._ret_chain(ins, cold=True)
            else:
                # Lock API or frontier reached through a pointer: the origin runs it.
                self._exit(KD_X_FRONTIER, ins.addr, cold=True)
        miss = "indmiss_%x" % ins.addr
        self._jmp(miss)
        self.asm.label(miss, cold=True)
        self._ind_capture(ins)
        self._exit(KD_X_MISS_IND, ins.addr, cold=True)

    def _thread_guard(self, ins):
        """In front of rdpkru, and of a popfq whose flags image has AC:

            [testb $4, 2(%rsp);  jz ok]        popfq only: AC in the image?
            testb $4, %gs:pinned;  jnz hb      another address space or keys
          ok:

        hb is a frontier exit at the instruction (KD_X_OP_USER): the origin
        runs it. popfq replaces the flags, so they are dead in front of it;
        rdpkru leaves them alone (pushfq/popfq around the test when live)."""
        hb, ok = "thrhb_%x" % ins.addr, "throk_%x" % ins.addr
        pinned = _gs_abs_modrm(self.info.pcpu_pinned)
        live = False
        if ins.uguard == "popf":
            self.asm.raw(b"\xf6\x44\x24\x02\x04")       # testb $4, 2(%rsp)
            self._jcc(0x4, ok)
        else:
            nxt = self.ins.get(ins.addr + ins.size)
            live = nxt is None or self._flags_live(nxt)
            if live:
                self.asm.raw(b"\x9c")                      # pushfq
        self.asm.raw(b"\x65\xf6" + pinned + b"\x04")
        self._jcc(0x5, hb)
        if live:
            self.asm.raw(b"\x9d")                          # popfq
        self.asm.label(ok)
        self.asm.label(hb, cold=True)
        if live:
            self.asm.raw(b"\x9d", cold=True)
        self._exit(KD_X_FRONTIER | (KD_X_OP_USER << 8), ins.addr, cold=True)
        if ins.uguard == "pkru":
            self.user_guards += 1       # the image depends on bit 2 (KD_LOAD_USER)

    def _plain(self, ins):
        if ins.uguard is not None:
            self._thread_guard(ins)
        if ins.guard:
            self._pinned_guard(ins)
        if ins.exfix is not None:
            # The image's exception-table entry (Image.ex_entries): this
            # copy, and its fixup. A fixup at the next instruction is the
            # position right after the copy, where execution continues
            # anyway (the next instruction, or the jump to it); any other
            # is the copy of the target, or an exit to it.
            n = len(self.ex)
            self.asm.label("ex_%d" % n)
            self.asm.raw(ins.raw)
            if ins.exfix == ins.addr + ins.size:
                fix = "exfix_%d" % n
                self.asm.label(fix)
            else:
                fix = self._ref(ins.exfix)
            self.ex.append((ins.addr, "ex_%d" % n, fix, "exrs_%d" % n if ins.exrs else None))
            return
        if ins.patch is None:
            self.asm.raw(ins.raw)
            return
        off, target, absolute = ins.patch
        raw, size = ins.raw, ins.size
        if absolute:
            self.asm.raw(raw[:off] + _simm32(target) + raw[off + 4:])
        else:
            self.asm.emit(size, lambda pc, L: raw[:off] + _rel32(target, pc + size) + raw[off + 4:])

    def _emit(self, ins, learned):
        kind = ins.kind
        nxt = ins.addr + ins.size
        if kind == "plain":
            self._plain(ins)
        elif kind == "skip":
            pass
        elif kind == "call":
            self._push_ret(nxt)
            self._jmp(self._ref(ins.target))
        elif kind == "jmp":
            self._jmp(self._ref(ins.target))
        elif kind == "jcc":
            self._jcc(ins.op, self._ref(ins.target))
        elif kind == "jshort":
            # jrcxz/loop only have rel8 forms: hop to a rel32 jump.
            self.asm.raw(ins.raw[:-1] + b"\x02" + b"\xeb\x05")
            self._jmp(self._ref(ins.target))
        elif kind == "native_call":
            if ins.irqguard:
                self._irq_guard(ins)
            self._call_native(ins.target)
        elif kind == "native_tail":
            if ins.irqguard:
                self._irq_guard(ins)
            self._call_native(ins.target)
            self._ret_chain(ins)
        elif kind == "unlock_call":
            self._root_check(ins, tail=False)
            self._call_native(ins.target)
        elif kind == "unlock_tail":
            self._root_check(ins, tail=True)
            self._call_native(ins.target)
            self._ret_chain(ins)
        elif kind == "acquire_call":
            self._exit(KD_X_ACQUIRE | (ins.op << 8), ins.addr, resume=self._ref(nxt))
        elif kind == "acquire_tail":
            self._exit(KD_X_ACQUIRE | (ins.op << 8) | KD_X_TAIL, ins.addr)
        elif kind == "ret":
            self._ret_chain(ins)
        elif kind in ("ind_call", "ind_jmp"):
            self._indirect(ins, learned)
        elif kind == "frontier":
            self._exit(KD_X_FRONTIER, ins.addr)
        elif kind == "resched_point":
            self._resched_point(ins)
        elif kind == "stac":
            self._user_guard(ins)
            self.asm.raw(ins.raw)
        else:
            raise TranslationError("unknown instruction kind %s" % kind)

    def build(self, site, learned=None):
        """Decode and lay out the copy for `site`.

        Returns an Image; call Image.link(base) once the load address is
        known.
        """
        learned = learned or Learned()
        self.site = site
        self._decode(site, learned)
        self.pcpu_frontiers = self.pcpu_refused + self._pcpu_spans(learned)
        self.ret_sites = self._return_sites(learned)
        self.asm = Asm()
        self.guards = 0
        self.guards_pf = 0
        self.native_flushes = 0
        self.missing = set()
        self.ret_pads = set()
        # Exception-table entries: (source address, copy label, fixup label,
        # restart label or None).
        self.ex = []
        self.user_guards = 0

        addrs = sorted(self.ins)
        for i, addr in enumerate(addrs):
            ins = self.ins[addr]
            self.asm.label(_loc(addr))
            self._emit(ins, learned)
            nxt = addr + ins.size
            if ins.falls and (i + 1 == len(addrs) or addrs[i + 1] != nxt):
                self._jmp(self._ref(nxt))

        for target in sorted(self.ret_pads):
            self.asm.label("retpad_%x" % target, cold=True)
            self.asm.raw(b"\x48\x8d\x64\x24\x08", cold=True)    # lea rsp,[rsp+8]
            self._jmp(self._ref(target), cold=True)
        # Restart stubs: the kernel continues here after a fault of the
        # entry's instruction that the native kernel would handle, with the
        # registers and flags of the fault (AC included; kd_jit_exit clears
        # it and the origin gets it back with its flags). The origin then
        # runs that instruction again itself.
        for orig, _insn, _fix, rs in list(self.ex):
            if rs is not None:
                self.asm.label(rs, cold=True)
                self._exit(KD_X_FRONTIER | (KD_X_OP_USER << 8), orig, cold=True)
        for addr in sorted(self.missing):
            self.asm.label("miss_%x" % addr, cold=True)
            self._exit(KD_X_MISS_CODE, addr, cold=True)

        image = Image(site, self.asm, len(self.ins))
        image.pcpu_frontiers = self.pcpu_frontiers
        image.guards = self.guards
        image.guards_pf = self.guards_pf
        image.native_flushes = self.native_flushes
        image.ex = list(self.ex)
        image.user_guards = self.user_guards
        return image


class Image:
    def __init__(self, site, asm, insns):
        self.site = site
        self.asm = asm
        self.insns = insns
        self.size = asm.size()
        self.ex = []
        self.ex_entries = []
        self.user_guards = 0

    def alloc_size(self):
        """Bytes to reserve: the code, then the two exception tables the
        kernel writes at its 8-byte aligned end (12 bytes an entry each: the
        entries, and their restart twins)."""
        if not self.ex:
            return self.size
        return ((self.size + 7) & ~7) + 24 * len(self.ex)

    def link(self, base):
        """Returns (bytes, offset of the site's entry) for load address `base`,
        and sets ex_entries: (insn_off, fixup_off, orig, restart_off) for the
        kernel (restart_off 0: the entry has no restart stub)."""
        text, labels = self.asm.link(base)
        self.ex_entries = [(labels[insn] - base, labels[fix] - base, orig,
                            labels[rs] - base if rs is not None else 0)
                           for orig, insn, fix, rs in self.ex]
        self.labels = labels
        return text, labels[_loc(self.site)] - base

    def source_map(self, base):
        """(image offset, source address) of every copied instruction, by
        offset, after link(): an address in the image belongs to the last
        source instruction at or below it (guards and exit stubs to the one
        they serve or follow)."""
        out = []
        for name, addr in self.labels.items():
            if name.startswith("loc_"):
                out.append((addr - base, int(name[4:], 16)))
        out.sort()
        return out

    def hot_size(self):
        """Bytes of the hot section; the cold one (exit stubs, landing pads,
        return pads) follows it."""
        return sum(size for size, _ in self.asm.sec[0])
