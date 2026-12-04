# Ceph on aarch64: bug hunt and scalability findings

This is a handoff for an agent or engineer who will re-run these
experiments on bigger hardware. It covers what was found, how it was
measured, how confident each result is, and what to measure next.

All code changes are on branches in **https://github.com/JBakamovic/ceph**.
Every branch is based on upstream `main` at **`179b4aeed12`**. The scripts
used for the measurements are in `scripts/` (see "Harness"). They contain
hard-coded paths under `/home/dev/...`, so adapt them before use.

## 1. Environment the numbers come from

| | |
|---|---|
| CPU | Arm Neoverse-N1, **16 vCPU, VM**, 1 NUMA node, LSE atomics present |
| RAM / disk | 62 GiB / 504 GiB |
| OS / toolchain | Debian 13, kernel 6.12 (arm64, 4 KiB pages), GCC 14.2 (default `-moutline-atomics`), glibc 2.41 |
| Ceph build | `RelWithDebInfo`, `-DENABLE_GIT_VERSION=OFF` (needed for A/B, see "Pitfalls") |
| Run-to-run noise | ~5% on OSD throughput, ~1-2% on RGW throughput, ~0.2% on instructions per op |

**Main limitation:** with 16 vCPUs, the OSD got at most 8 cores (the clients
needed the rest) and RGW at most 4. Any contention effect that grows with
core count is under-measured here. Repeat the measurements on a machine
with many more cores (ideally 64-128 cores, bare metal) and with more
rounds per data point.

## 2. Branch index (most valuable first)

All branches are re-authored as `Jusufadis Bakamovic <jbakam@gmail.com>`.
**None has a `Signed-off-by` line yet**, and Ceph CI requires one: add it
with `git rebase --exec 'git commit --amend --no-edit -s' main` before
opening a PR. Each commit message has the full rationale and the numbers,
so read it before re-measuring.

| Branch (tip) | Change | Result here | Confidence |
|---|---|---|---|
| `wip-rgw-beast-tcp-nodelay-default` (`6620d9ba7e2`) | Beast frontend: `tcp_nodelay=1` by default | Small-response latency **48 ms → ~4 ms** | High (deterministic) |
| `wip-rgw-beast-lazy-timeout` (`552b33412ed`) | Lazy per-connection request timeout timer | RGW GET throughput **+26%**, −20% cycles/request (default threads) | High (2 rounds, ~1% noise) |
| `wip-perfcounters-sharded` (`7ad2747a9b3`) | Shard accumulating PerfCounters per thread | OSD 4 KiB random-read IOPS **+11%** on 8 cores, −14% cycles/read | Medium (2 rounds, ~5% noise) |
| `wip-osd-trim-to-aggressive-walk` (`c6f80e85f26`) | Skip the PG log walk when the log has ≤ target entries | After a PG split: **−6.4% OSD CPU/write, +17% IOPS** | Medium-high (2 alternations, mechanism confirmed) |
| `wip-rgw-restore-shutdown-hang` (`ce5d4e636cc`) | Stop the restore worker before the io_context ends | radosgw hung on early shutdown in **20/20 → 0/20** runs | High (deterministic) |
| `wip-rgw-init-timeout-exit` (`2de9699afeb`) | `_exit()` instead of `exit()` in the init-timeout handler | radosgw crashed on init timeout in **43% → 0%** of runs (100 runs each) | High |
| `wip-rgw-lost-wakeups` (`0d79ad462f6`, 2 commits) | Set stop/pause flags under the waiter's mutex (Lua background, RGWIndexCompletionManager) | TSAN races 8-9 → 0 per run (`unittest_rgw_lua`) | High for the races; the lost wakeup itself was not reproduced |
| `wip-rgw-logback-async-shutdown` (`1d3caa9d955`) | `logback_generations::async_shutdown()` | Fixes a heap-use-after-free (ASAN); leaked watches 10/11 → 0 | High. **`unittest_log_backing` still hangs** (separate deadlock, see commit message) |
| `wip-tsan-startup-races` (`1f225e5618e`, 3 commits) | mempool `get_pool()`, perf counters published before the service thread starts, libc allocator for TSAN builds | TSAN reports 133 → 0 and 36 → 0; tcmalloc references in a TSAN build 186 → 0 | High |
| `wip-alloc-aging-build-fix` (`1533d267c9b`) | Make `unittest_alloc_aging` compile again | 16/16 tests pass under ASAN | High |
| `wip-osd-read-scaling` (`b69655a44de`, 2 commits) | Lock-free fast path in `maybe_share_map`; split op-history queue | Lock-site CPU share halved / quartered; **throughput change below noise** | **Unproven.** Needs a many-core machine |

### 2.1 What to re-measure, per branch

- **tcp_nodelay default.** The stall is TCP delayed-ACK behaviour, so test
  it on a **real network** between two hosts (here it was loopback, with
  the client forcing `TCP_MAXSEG` to 1448 / 8948 to model Ethernet and
  jumbo frames). Expected: GETs of objects up to about 1 KiB (1500 MTU)
  or about 8 KiB (9000 MTU), 404s and short listings take ~40 ms longer
  with `tcp_nodelay=0`. Also worth trying: Windows and macOS S3 clients
  (Windows delays ACKs for up to 200 ms by default), TLS frontends
  (untested), and RGW behind haproxy/ingress.
  Scripts: `msslat.py`, `msslat2.py`, `nodelay-mss.sh`, `nodelay-misc.sh`,
  `nodelay-verify.sh`.
- **Lazy timeout.** Sweep RGW cores (1-16+) × `rgw_thread_pool_size`
  (8, 2×cores, 128, 512) on main vs the branch. Here, with 4 RGW cores:
  main 962/967 req/s → branch 1231/1205 at the default 128 threads, and
  1628/1571 → 1713/1706 with 8 threads. Scripts: `rgw-sweep.sh`,
  `lazy-ab.sh`, `rand-get.lua`, `timeout-check.{sh,py}` (checks the
  timeout still fires: 2.00 s on both main and the branch).
- **Sharded perf counters.** The main candidate for a many-core gain.
  Sweep OSD cores 1/2/4/8/16/32/64 on main vs the branch, with at least
  5 rounds per point. Here: 8 cores main 23065/21942 IOPS → branch
  25936/24172; no change at 1 core; writes unchanged. Also check client
  processes (librados also gets the 16 shards; ~480 KiB extra per OSD),
  and audit for hot-path `set()` calls on counter-type counters (each
  sums 16 shards). Scripts: `shard-ab.sh`, `shard-prof.sh`,
  `perfctr-ab.sh` (`perf=false` upper bound), `core-sweep.sh`, `osd-sweep.sh`.
- **PG log walk after a split.** Reproduce: fill a 4-PG pool, split it to
  64, measure writes. Here, `calc_trim_to_aggressive` took 8.34% of OSD
  CPU on main and 0.06% with the fix. In an S3 PUT profile it was 28.5% of
  OSD CPU while RGW's freshly autoscaled pools were in that state. On a
  real cluster, measure how long the post-split window lasts. Script:
  `split-ab.sh`.
- **osd-read-scaling.** Only worth pursuing if many cores show a gain.
  Same harness as the sharded counters (`read-ab.sh` prints the share of
  each lock site). Also run it combined with the sharded counters, since
  removing the bigger contention may expose these sites.

## 3. Results that did not pan out (don't repeat blindly)

- **Inline LSE atomics** (`-march=armv8-a+lse`, i.e. no outline-atomic
  calls) and **`-mcpu=neoverse-n1`** on the messenger benchmark: −1.6% to
  −1.7% instructions per message, **no throughput change**. The messenger
  is bound by kernel time and context switches (~2 per message, about half
  of all cycles in the kernel) and by instruction-cache misses
  (~2800 L1I refills per message), not by atomics.
- **`ceph_perf_msgr_server/client`** as a scalability proxy: its server
  uses a single-lock `ThreadPool` (unlike the OSD's sharded queue), and
  78% of its thread wakeups come from that. Throughput plateaus at
  ~16.5k msg/s with 3.3 of 8 cores busy, and more threads make it worse.
  The messenger dispatch throttle mutex is only ~3%
  (`ms_dispatch_throttle_bytes=0`).
- **memstore** for OSD scaling tests: it reports itself as rotational
  (`ObjectStore::is_rotational()` defaults to true), so the OSD uses HDD
  sharding (1 shard × 5 threads), and its per-op cost (~1.7M cycles)
  dominates everything. Use **BlueStore on a `brd` RAM disk** instead.
- **Disabling the op tracker** (`osd_enable_op_tracker=false`) on the
  sharded-counter build: inconclusive, inside the noise on 8 cores.
- **Unit tests under TSAN** (241 tests): no test failed for a real reason
  (only a WAL-v2 timing check and a backtrace regex). The useful TSAN
  output came from live daemons.
- **ASAN on a live cluster** (RADOS, EC, RBD incl. clone/flatten/migration,
  S3, OSD kill -9 / restart / backfill, deep scrub): **0 memory errors**.

## 4. Harness (how the numbers were produced)

Common pattern: a **separate vstart cluster** (`VSTART_DEST=...`,
`CEPH_PORT=...`) so the developer's own cluster is untouched; **pin
daemons and clients to disjoint CPUs** with `taskset`; measure **cycles
per op** = `perf stat -e cycles -p <daemon>` over a fixed 14 s window in
the middle of the run, divided by ops completed in that window (from the
daemon's own perf counters, or client IOPS × window when the counters
are disabled).

- **OSD:** `sudo modprobe brd rd_nr=1 rd_size=16777216`, then
  `vstart.sh -n --bluestore --bluestore-devs /dev/ram0`, 1 OSD (detected
  as SSD: 8 shards × 2 threads), OSD on CPUs 0-7, monitor and manager
  moved to CPU 15. `rados bench` clients on CPUs 8-15 (16 clients × `-t 16`,
  4 KiB, `--no-cleanup` so cleanup is not counted).
  Scripts: `osd-sweep.sh` (client sweep), `core-sweep.sh` (OSD core sweep),
  `osd-prof-rand.sh` (profile, optionally DWARF).
- **RGW:** radosgw on the same cluster, `taskset` to K cores, a public-read
  bucket with 1000 × 4 KiB objects, `wrk -t4 -c64` with `rand-get.lua`.
  Scripts: `rgw-sweep.sh`, `rgw-prof.sh`. `s3mp.py` is a multi-process
  boto3 load generator (too slow for saturation, fine for checks).
- **A/B of binaries:** build each variant from its commit, copy the binary
  (`ceph-osd` links Ceph's common code statically, so the binary alone is
  enough), restart the daemon on that binary, and alternate variants
  across rounds (`read-ab.sh`, `shard-ab.sh`, `lazy-ab.sh`). Always assert
  that the running process is the intended binary (`readlink /proc/PID/exe`).
- **Attributing contention:** `perf record --call-graph dwarf` (Ceph has
  no frame pointers), then `perf script --no-inline --symbols=<helper>`
  (without `--no-inline` it takes over 30 minutes) piped into
  `atomcallers.py` / `futexcallers.py` / `wakeclass.py`. These map
  `__aarch64_ldadd8_acq_rel` (shared counters), `__aarch64_swp1_acq`
  (`ceph::spinlock`), `__aarch64_cas4_acq` (mutex) and `try_to_wake_up` to
  Ceph call sites. `percyc2.py` diffs two profiles in cycles per op per symbol.
- **Bug hunt:** `hunt.sh` (+ `rbd-phase.sh`, `s3load.py`) runs a 7-phase
  workload against an ASAN or TSAN vstart cluster; `tsan-triage.py`
  groups TSAN reports by known category.

## 5. Pitfalls hit (save yourself the time)

- **Version string mismatch:** Ceph refuses plugins (EC, compressor) built
  at a different git commit. Variants built from different commits won't
  start next to shared plugins or the monitor. Use `-DENABLE_GIT_VERSION=OFF`.
- **Copied binaries change the process name** (`ceph-osd.main`,
  `radosgw.lazy`): `pgrep -x ceph-osd` no longer finds them. Match the
  command line plus a `comm` prefix. This silently invalidated several runs.
- **`pkill -f <pattern>`** also matches the shell running it; use PIDs.
- **`rados bench write` without `--no-cleanup`**: the delete phase was
  counted into the CPU window.
- **Two concurrent `perf record`** runs exceed `perf_event_mlock_kb`; raise it.
- **TSAN builds can't start vstart:** `ceph.in` only preloads the ASAN
  runtime, so the `ceph` CLI fails to import `rados`
  (`libtsan.so.2: cannot allocate memory in static TLS block`). Either patch
  the generated `bin/ceph`, or fix `ceph.in`/`FindSanitizers.cmake`
  (a small upstream fix, not done). TSAN radosgw also needs a large
  `rgw_init_timeout`.
- **On the original dev VM** the Claude session's systemd unit restarted
  several times a day and SIGKILLed everything started from it. Long jobs
  and clusters were run via `systemd-run --user` with output to files.

## 6. Open leads not yet turned into branches

1. **`rgw_thread_pool_size` default (128).** On 4 RGW cores, 8 threads
   gave **+60%** req/s over 128 (+40% even with the lazy timer). The rest
   of the cost is asio waking idle threads (`scheduler::do_run_one`,
   strand posts). Not proposed yet because some RGW paths still block a
   thread (`null_yield` librados calls), and a small pool could stall under
   slow requests. Next: a mixed workload (slow listings, multipart, a
   throttled OSD) at 8 vs 128 threads, on large core counts.
2. **Remaining OSD read-path contention** after sharding the counters:
   op tracker locks, BlueStore `OnodeSpace::lookup` cache-shard mutex
   (cache shards aren't aligned with OSD op shards), op refcounts in
   `PGOpItem::maybe_get_op`, PG/connection locks. Each was <1% of OSD CPU
   on 8 cores; they may matter at 64+ cores.
3. **Messenger:** 2 context switches per message and heavy
   instruction-cache pressure; `ProtocolV2::send_message` reads `state`
   under a different mutex from the one that writes it (a TSAN-confirmed
   race, needs protocol analysis). Three plain `bool` stop flags
   (`AdminSocket::m_shutdown`, `KernelDevice::aio_stop`, messenger
   `Worker::done`) should be `std::atomic<bool>`.
4. **RGW datalog:** `logback_generations::operator()` runs `handle_notify`
   with `async::use_blocked` (since `a9d718331c7`), so `unittest_log_backing`
   deadlocks on a single-threaded io_context. Needs the notify-handler
   rework the original author mentioned.
5. **TSAN + vstart** (see Pitfalls) and **TSAN suppressions**: Ceph ships
   no `qa/tsan.supp`; 65,654 unit-test warnings, mostly the fatal-signal
   handler, mempool `get_pool` (fixed), and `mutex_debug`.
