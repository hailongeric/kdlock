#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""kdlock translator daemon.

Drains events from /dev/kdlock, keeps cumulative per-site knowledge, and
publishes one image per contended lock call site.

  REQUEST          a site is contended and has no image: build one.
  MISS_CODE/IND/RET  generated code met a target it does not know: add it
                   to the site's knowledge and rebuild.
  SITE_OFF         the kernel switched a site off because most sections
                   were handed back; a rebuild with new knowledge switches
                   it on again, otherwise it stays off.
  TEXT_GONE        module text went away and the kernel dropped every
                   image: forget what was learned about that range and
                   republish the rest.

An allow list (--allow, a file of function-name patterns) limits which
sites get images at all: a site whose function matches no pattern is
never built, so its waiters keep queueing plainly. This is how delegation
is switched on one lock user at a time in a kernel where every lock is a
kdlock (CONFIG_KDLOCK_ALL). Refused sites are counted and, with -v,
printed once each, which also shows which sites a workload contends.

Without --allow every contended lock user gets an image as soon as the
kernel asks for it. A deny list takes sites out again: patterns given
with --deny, and automatically (kept in the state file) a site whose image
the translator cannot build, and a site whose complete image (nothing
learned since it was built) the kernel switched off --deny-after times in
a row for handing back more than kd_site_bad_pct percent of its sections.
A denied site's image is dropped and its waiters queue plainly. The first
kind stays denied; the second for --deny-time seconds, doubled at each
repeat, because how much a site hands back depends on the workload.

Every build is based on one text generation; if modules come or go before
the image is loaded, the kernel refuses it and the site is built again.

The kernel never waits for this process. A section that meets unknown code
is handed back to its own task; the daemon only improves later runs.

Knowledge is stored per kernel build in a JSON file, so a restart resumes
with everything learned so far. It is keyed by text address and therefore
discarded when the release string or the build (uname -v) changes: a
rebuild under the same release moves the text, and the sites and targets of
the previous build would otherwise be republished as images for addresses
that are no longer lock calls (seen with 124 stored sites of which most
were from earlier builds).
"""

import argparse
import errno
import fnmatch
import json
import os
import signal
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from kdjit.kernel import (Device, KernelView, KD_EV_MISS_CODE, KD_EV_MISS_IND,  # noqa: E402
                          KD_EV_MISS_RET, KD_EV_REQUEST, KD_EV_SITE_OFF, KD_EV_TEXT_GONE,
                          KD_EV_HANDBACK, KD_X_OPEN, KD_X_UNLOCK, KD_LOAD_USER)
from kdjit.translator import Learned, TranslationError, Translator  # noqa: E402


class Daemon:
    def __init__(self, args):
        self.args = args
        self.dev = Device(args.device)
        self.info = self.dev.info()
        self.kv = KernelView(self.dev)
        config = {}
        if args.config:
            with open(args.config) as f:
                config = json.load(f)
        self.translator = Translator(self.kv, self.info, config)
        self.release = os.uname().release + " " + os.uname().version
        self.sites = {}         # site -> Learned
        self.dirty = {}         # site -> time of first unprocessed change
        self.failed = set()     # sites the translator could not handle
        self.allow = None       # function-name patterns, None: every site
        self.refused = {}       # site -> requests, sites outside the allow list
        if args.allow:
            with open(args.allow) as f:
                self.allow = [l.split("#")[0].strip() for l in f]
            self.allow = [p for p in self.allow if p]
        # The deny list: patterns from --deny, and the sites this daemon
        # gave up on itself (kept in the state file). With no allow list
        # every contended lock user is translated when the kernel asks for
        # it (KD_REQ_THRESHOLD contended acquisitions in delegation mode);
        # a site leaves again when the translator cannot build its image or
        # when the kernel keeps switching it off for handing back too much.
        self.deny = []
        if args.deny:
            with open(args.deny) as f:
                self.deny = [l.split("#")[0].strip() for l in f]
            self.deny = [p for p in self.deny if p]
        self.denied = {}        # site -> reason
        self.denied_until = {}  # site -> time the denial ends (handback denials)
        self.deny_count = {}    # site -> times denied for handing back
        self.learn_gen = {}     # site -> number of things learned
        self.loaded_gen = {}    # site -> learn_gen of the image now loaded
        self.offs = {}          # site -> switch-offs in a row of an up-to-date image
        self.missed = {}        # site -> miss reports since its image was published
        self.stop = False
        self._load_state()

    # ---- persistent knowledge -------------------------------------------------

    def _load_state(self):
        path = self.args.state
        if not path or not os.path.exists(path):
            return
        with open(path) as f:
            data = json.load(f)
        if data.get("release") != self.release:
            print("state file is for %s, ignoring" % data.get("release"))
            return
        for site, learned in data.get("sites", {}).items():
            self.sites[int(site)] = Learned.from_json(learned)
        if not self.args.retry_denied:
            # Only what the translator could not build is kept across runs.
            self.denied = {int(s): why for s, why in data.get("denied", {}).items()}
            for site in self.denied:
                self.sites.pop(site, None)
        # Republish everything known: images do not survive a reboot.
        now = time.monotonic()
        for site in self.sites:
            self.dirty[site] = now - self.args.settle
        # A changed allow list applies to stored sites as well, and to
        # their images, which an earlier daemon may have left loaded.
        for site in [s for s in self.sites if not self.allowed(s)]:
            del self.sites[site]
            self.dirty.pop(site, None)
            try:
                self.dev.site_drop(site)
            except OSError:
                pass

    def _save_state(self):
        path = self.args.state
        if not path:
            return
        data = {"release": self.release,
                "sites": {str(s): l.to_json() for s, l in self.sites.items()},
                "denied": {str(s): why for s, why in self.denied.items()
                           if s not in self.denied_until}}
        tmp = path + ".tmp"
        with open(tmp, "w") as f:
            json.dump(data, f)
        os.replace(tmp, path)

    # ---- events ---------------------------------------------------------------

    def _mark(self, site):
        self.dirty.setdefault(site, time.monotonic())

    def _text_gone(self, start, end):
        """The kernel dropped all images; [start, end) no longer exists."""
        def keep(a):
            return not start <= a < end

        for site in list(self.sites):
            if not keep(site):
                del self.sites[site]
                self.dirty.pop(site, None)
                continue
            learned = self.sites[site]
            learned.code = {a for a in learned.code if keep(a)}
            for table in (learned.ind, learned.ret):
                for k in list(table):
                    table[k] = {a for a in table[k] if keep(a)}
                    if not keep(k) or not table[k]:
                        del table[k]
            self._mark(site)
        self.failed = {s for s in self.failed if keep(s)}
        if self.args.verbose:
            print("text %#x-%#x gone; republishing %d sites" % (start, end, len(self.sites)))

    def _where(self, addr):
        if not addr:
            return "-"
        f = self.kv.func_of(addr)
        names = self.kv.names(f) if f is not None else ()
        return "%s+%#x" % (names[0], addr - f) if names else "%#x" % addr

    def allowed(self, site):
        if self.allow is None and not self.deny:
            return True
        # Modules loaded since the last build: their symbols are new.
        self.kv.sync()
        f = self.kv.func_of(site)
        names = self.kv.names(f) if f is not None else ()
        if any(fnmatch.fnmatchcase(n, p) for n in names for p in self.deny):
            return False
        return self.allow is None or \
            any(fnmatch.fnmatchcase(n, p) for n in names for p in self.allow)

    def _deny(self, site, why, seconds=None):
        """Give a site up: no image. For good when the translator cannot
        build one; for @seconds when it handed back too much, because that
        depends on what runs (an unmap completes in the copy until the
        memory was touched and it has a TLB to flush)."""
        self.denied[site] = why
        if seconds:
            # What was learned about the site stays: the denial ends, and a
            # site that starts again from nothing hands every section back
            # until it has relearned its paths (it did until 2026-11-23:
            # mmap's and munmap's sites lost their knowledge each time a
            # workload that flushes TLBs got them denied).
            self.denied_until[site] = time.monotonic() + seconds
        else:
            self.sites.pop(site, None)
        self.dirty.pop(site, None)
        try:
            self.dev.site_drop(site)
        except OSError:
            pass
        print("site %#x (%s): denied: %s" % (site, self._where(site), why))

    def handle(self, event):
        kind, _cpu, site, ip, target = event
        if kind == KD_EV_TEXT_GONE:
            self._text_gone(site, ip)
            return
        if kind == KD_EV_HANDBACK:
            if self.args.verbose:
                # An exit of kind "unlock" is no handback: the section
                # completed, with the preempt count or IRQ-off still raised
                # by its own code (done_in_region).
                if target & 0xff == KD_X_UNLOCK:
                    # Above the exit code: the preempt count's excess and
                    # whether interrupts were off (kd_exec_one()).
                    print("site %#x: completed inside a region at %s, exit %#x, preempt count +%#x, "
                          "interrupts %s" % (site, self._where(ip), target & 0xffffffff,
                                             (target >> 32) & 0xffff,
                                             "off" if (target >> 48) & 1 else "on"))
                elif target & KD_X_OPEN:
                    # The rest of the region runs on the origin's CPU: what
                    # the section did to the executor's per-CPU data stays
                    # there (a per-CPU lock byte stays set).
                    # With the executor's CPU and the time, to match a
                    # per-CPU lock byte found set on that CPU later.
                    print("site %#x: handback with a region open at %s, exit %#x, preempt count +%#x, "
                          "interrupts %s, cpu %d, %s" % (
                              site, self._where(ip), target & 0xffffffff & ~KD_X_OPEN,
                              (target >> 32) & 0xffff, "off" if (target >> 48) & 1 else "on",
                              _cpu, time.strftime("%H:%M:%S")))
                else:
                    print("site %#x: handback at %s, exit %#x" % (site, self._where(ip), target))
            return
        if site in self.denied_until and time.monotonic() >= self.denied_until[site]:
            del self.denied_until[site]
            del self.denied[site]
            self.offs.pop(site, None)
            if site in self.sites:
                self._mark(site)
            if self.args.verbose:
                print("site %#x (%s): denial over" % (site, self._where(site)))
        if site in self.failed or site in self.denied:
            return
        if site in self.refused:
            self.refused[site] += 1
            return
        if not self.allowed(site):
            self.refused[site] = 1
            self.sites.pop(site, None)
            self.dirty.pop(site, None)
            if self.args.verbose:
                print("site %#x (%s): not allowed (allow or deny list)" %
                      (site, self._where(site)))
            return
        if kind == KD_EV_REQUEST:
            # The kernel only asks for a site that has no image (new, or
            # dropped with its text), so always build it.
            self.sites.setdefault(site, Learned())
            self._mark(site)
            return
        learned = self.sites.setdefault(site, Learned())
        if kind in (KD_EV_MISS_CODE, KD_EV_MISS_IND, KD_EV_MISS_RET):
            # Counted whether or not the miss is new: a report read after
            # the current image was published may still come from the one
            # it replaced (the ring is read between builds of seconds).
            self.missed[site] = self.missed.get(site, 0) + 1
        if self.args.verbose and kind in (KD_EV_MISS_CODE, KD_EV_MISS_IND, KD_EV_MISS_RET):
            names = {KD_EV_MISS_CODE: "code", KD_EV_MISS_IND: "ind", KD_EV_MISS_RET: "ret"}
            print("site %#x: miss %s at %s -> %s" %
                  (site, names[kind], self._where(ip), self._where(target)))
        if kind == KD_EV_MISS_CODE:
            if ip not in learned.code:
                learned.code.add(ip)
                self.learn_gen[site] = self.learn_gen.get(site, 0) + 1
                self._mark(site)
        elif kind == KD_EV_MISS_IND:
            if self.args.skip_target and any(
                    fnmatch.fnmatchcase(n, p) for n in self.kv.names(self.kv.func_of(target) or 0)
                    for p in self.args.skip_target):
                return          # test option: keep this exit a handback
            if target not in learned.ind[ip]:
                learned.ind[ip].add(target)
                self.learn_gen[site] = self.learn_gen.get(site, 0) + 1
                self._mark(site)
        elif kind == KD_EV_MISS_RET:
            if target not in learned.ret[ip]:
                learned.ret[ip].add(target)
                self.learn_gen[site] = self.learn_gen.get(site, 0) + 1
                self._mark(site)
        elif kind == KD_EV_SITE_OFF:
            # The kernel found more than kd_site_bad_pct percent of the
            # last sections handed back and stopped using the image for a
            # while. While the site still learns, that is expected: the
            # image in the kernel is older than what is known (a rebuild
            # is pending or queued behind other sites), and the same miss
            # repeats until it arrives. Only an image that has everything
            # learned and is switched off --deny-after times in a row will
            # not get better by itself. "Everything learned" also needs no
            # miss reported since the image was published: reports of the
            # image it replaced arrive after its publication, and without
            # this check they made an image that was still learning look
            # complete (mmap's site in will-it-scale mmap1 was denied in its
            # first 10 s of learning, metis-20261201-64cpu README section 9).
            current = site not in self.dirty and \
                self.loaded_gen.get(site) == self.learn_gen.get(site, 0) and \
                not self.missed.get(site, 0)
            n = self.offs.get(site, 0) + 1 if current else 0
            self.offs[site] = n
            if self.args.verbose:
                print("site %#x switched off by the kernel (%d handed back; %s)" %
                      (site, target, "%d in a row" % n if current else "still learning"))
            if self.args.deny_after and n >= self.args.deny_after:
                k = self.deny_count.get(site, 0)
                self.deny_count[site] = k + 1
                seconds = self.args.deny_time * (1 << min(k, 4))
                self._deny(site, "handed back too much: a complete image switched off "
                                 "%d times in a row; denied for %d s" % (n, seconds), seconds)

    # ---- publication ----------------------------------------------------------

    def publish(self, site, gen):
        """Build, link for the kernel-chosen address, and load one image."""
        try:
            built_gen = self.learn_gen.get(site, 0)
            image = self.translator.build(site, self.sites[site])
            image_id, base = self.dev.image_alloc(image.alloc_size())
            text, entry = image.link(base)
            self.dev.image_load(image_id, site, entry, text, gen, image.ex_entries,
                                KD_LOAD_USER if image.user_guards else 0)
            self.loaded_gen[site] = built_gen
            self.missed[site] = 0
        except OSError as err:
            if err.errno == errno.ESTALE:
                # Modules came or went during the build: build again.
                self._mark(site)
                return
            if err.errno == errno.ENOENT:
                # The site's text is gone; TEXT_GONE also reports it.
                self.sites.pop(site, None)
                return
            print("site %#x: %s" % (site, err))
            self.failed.add(site)
            return
        except TranslationError as err:
            self._deny(site, "translation: %s" % err)
            return
        if self.args.verbose:
            print("site %#x: %d instructions, %d bytes at %#x, %d pinned guards (%d saving flags), "
                  "%d native TLB flushes, %d exception-table entries, %d user access guards" %
                  (site, image.insns, len(text), base, getattr(image, "guards", 0),
                   getattr(image, "guards_pf", 0), getattr(image, "native_flushes", 0),
                   len(image.ex), image.user_guards))
            # Per-CPU regions the origin runs (translator _pcpu_spans()).
            for addr, why in image.pcpu_frontiers:
                print("site %#x: per-CPU frontier at %s: %s" %
                      (site, self._where(addr), why))
        if self.args.image_map:
            # Where each image is and which source instruction each of its
            # addresses copies, for profiles (bench/vm/ksample_report.py).
            with open(self.args.image_map, "a") as f:
                f.write(json.dumps({"site": site, "base": base, "size": len(text),
                                    "hot": image.hot_size(), "t": time.time(),
                                    "map": image.source_map(base)}) + "\n")
        if self.args.gs_report:
            # What per-CPU data the image can touch (Translator.gs_report()),
            # one JSON line per build; the last line of a site is its image.
            with open(self.args.gs_report, "a") as f:
                f.write(json.dumps({"site": "%#x" % site, "where": self._where(site),
                                    "insns": image.insns,
                                    "gs": self.translator.gs_report()}) + "\n")

    def run(self):
        if self.args.enable:
            self.dev.enable(True)
        while not self.stop:
            events = self.dev.events()
            for event in events:
                self.handle(event)

            # Let a burst of reports for one site settle into a single build.
            now = time.monotonic()
            ready = [s for s, t in self.dirty.items() if now - t >= self.args.settle]
            if ready:
                # One build per pass, the site with the most misses since
                # its image was published first, then the longest waiting.
                # A build takes seconds; built in the order the sites became
                # dirty, a site whose sections kept missing waited behind
                # every other site of the batch (mmap's behind the page
                # allocator's, about 25 s with every lock user allowed,
                # metis-20261201-64cpu README section 9), switched off by
                # the kernel meanwhile.
                site = max(ready, key=lambda s: (self.missed.get(s, 0), -self.dirty[s]))
                del self.dirty[site]
                # Text may have been patched or modules may have changed.
                gen = self.kv.sync()
                if site in self.sites and site not in self.failed and \
                        site not in self.denied:
                    self.publish(site, gen)
                # A build takes seconds and a start republishes every known
                # site: read the ring after each, or the reports of the
                # images just loaded are overwritten unread (it holds 4096
                # events) and their budgets are spent.
                for event in self.dev.events():
                    self.handle(event)
                self._save_state()
            if not events:
                time.sleep(self.args.poll)
        if self.args.enable:
            self.dev.enable(False)
        self._save_state()
        if self.denied:
            print("denied %d sites:" % len(self.denied))
            for site, why in sorted(self.denied.items()):
                print("  %#x %s: %s" % (site, self._where(site), why))
        if self.refused:
            print("refused %d sites outside the allow list:" % len(self.refused))
            for site, n in sorted(self.refused.items(), key=lambda x: -x[1]):
                print("  %6d  %#x %s" % (n, site, self._where(site)))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--device", default="/dev/kdlock")
    ap.add_argument("--state", default="/var/lib/kdlock/learned.json",
                    help="cumulative knowledge file ('' to disable)")
    ap.add_argument("--config", help="JSON overriding translator policy lists and budgets")
    ap.add_argument("--allow", help="file of function-name patterns (fnmatch), one per "
                    "line; only sites in matching functions get images")
    ap.add_argument("--deny", default=os.environ.get("KD_DENY"),
                    help="file of function-name patterns never to translate "
                         "(default: $KD_DENY)")
    ap.add_argument("--deny-after", type=int,
                    default=int(os.environ.get("KD_DENY_AFTER", "3")),
                    help="deny a site the kernel switched off this many times in a "
                         "row with nothing new learned (0: never; default 3, "
                         "or $KD_DENY_AFTER)")
    ap.add_argument("--deny-time", type=float,
                    default=float(os.environ.get("KD_DENY_TIME", "60")),
                    help="seconds a site stays denied for handing back too much, "
                         "doubled each time up to 16 times (default 60, or "
                         "$KD_DENY_TIME); what the translator cannot build stays "
                         "denied")
    ap.add_argument("--skip-target", action="append",
                    default=os.environ.get("KD_SKIP_TARGET", "").split() or None,
                    help="test option: never learn an indirect call to a function "
                         "matching this pattern, so that its call stays a handback "
                         "(repeatable; default $KD_SKIP_TARGET, space separated)")
    ap.add_argument("--retry-denied", action="store_true",
                    help="forget the sites denied in the state file")
    ap.add_argument("--poll", type=float, default=0.01, help="idle poll interval, seconds")
    ap.add_argument("--settle", type=float, default=0.05,
                    help="delay between a site's first new report and its rebuild")
    ap.add_argument("--no-enable", dest="enable", action="store_false",
                    help="do not switch delegation on at start / off at exit")
    ap.add_argument("-v", "--verbose", action="store_true")
    ap.add_argument("--image-map", default=os.environ.get("KD_IMAGE_MAP"),
                    help="append to this file, per image published, its address and "
                         "the source instruction of each of its offsets (or $KD_IMAGE_MAP)")
    ap.add_argument("--gs-report", help="append to this file, per image built, the "
                    "per-CPU (%%gs) data it can touch: symbol, class (origin: redirected "
                    "to the origin; cpu: identity and preempt count; executor: the "
                    "executor's copy; pointer: computed), reads, writes, functions")
    args = ap.parse_args()

    if args.state:
        os.makedirs(os.path.dirname(args.state) or ".", exist_ok=True)
    daemon = Daemon(args)

    def stop(_sig, _frame):
        daemon.stop = True

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    daemon.run()


if __name__ == "__main__":
    main()
