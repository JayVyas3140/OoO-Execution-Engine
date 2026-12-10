# OoO Execution Engine: Review and Optimization (optimized_v1)

Specs confirmed from source: 32-bit datapath, 32 arch regs with R0 hardwired to 0, 8-entry ROB, 4-entry RS,
one combinational ALU in a non-pipelined 3-cycle execution unit, RAT renaming to ROB tags, single CDB,
in-order commit. The core's interface is opcode/src1/src2/dest plus a valid/ready handshake.
There are no immediates, branches or memory operations.

**No functional bug was found in the original RTL.** Both versions pass the original testbenches and a new
reference-model random regression. The changes below improve performance, observability, hardware and
maintainability. Line numbers refer to the original files in `../optimization_baseline/rtl/`.

| # | Sev | Module (orig line) | Issue | Optimization | Expected or measured benefit | Verification status |
|---|---|---|---|---|---|---|
| 1 | High | ooo_core.sv:12-22 | The only output is `instr_ready`, so synthesis can remove the whole datapath and retirement is only visible through hierarchical references | Added `commit_valid/dest/value/tag` output ports (original ports kept) | Synthesizable, observable core | Compiles; ports driven by the ROB commit. Synthesis not run |
| 2 | High | execution_unit.sv:361-409, ooo_core.sv:314 | `busy` drops only on the edge after the final cycle, so the next issue waits 1 idle cycle: occupancy is 4 cycles for a 3-cycle unit | New `can_accept = !busy \|\| last_cycle`; the next instruction latches on the same edge the result is captured. Latency is still 3 | Measured: random CPI 4.12 → 3.18, about 23% fewer cycles | PASS (unit, core, random); 2386 back-to-back issues hit |
| 3 | Med | reservation_station.sv:158-175 | `dispatch_ready` is low when the RS is full even while an entry issues that cycle | Free vector = `~busy \| issue_sel`; dispatch may reuse the issuing slot | Removes a 1-cycle stall at RS saturation | PASS; 1523 reuse events hit |
| 4 | Med | reorder_buffer.sv:116, ooo_core.sv:296 | No allocation when the ROB is full even if the head commits that cycle | `allocate_valid = en && (!full \|\| commit)`, with the allocate block written after commit so it wins when tail==head | Removes a 1-cycle stall at ROB saturation | PASS; 1221 events hit |
| 5 | Med | reservation_station.sv:187-241, 599-626 | The 4× hand-unrolled RS (631 lines) re-evaluates the issue priority chain in the sequential release logic | Arrays and loops, one one-hot `issue_sel` reused for the mux and release, AND-OR output mux | Single select path, 631 → 122 lines | PASS (16/16 unit + core) |
| 6 | Low | reorder_buffer.sv:66, 183, 222-233 | Separate occupancy counter and inc/dec adder; `value[tail]<=0` adds a write-port mux | 4-bit wrap-bit pointers give full/empty by compare; clear removed (data gated by `ready`) | Fewer flops and adders (expected) | PASS (32/32 unit). Area unverified |
| 7 | Low | execution_unit.sv:280 | `integer cycle_count` (32 bits) | `$clog2`-sized counter (2 bits) | ~30 fewer flops (expected) | PASS (18/18 unit). Area unverified |
| 8 | Low | rat.sv:212, 229 | 32 × 3-bit tags are reset and cleared on commit without need | Only the 32-bit valid vector is reset and cleared; tags written on rename | Less reset fan-out (expected) | PASS (8/8 unit + core) |
| 9 | Low | ALU.sv:60 | `OP_SLT` compares **unsigned** although it is named like RISC-V signed SLT | **Not changed** to keep semantics. Decide whether signed was intended | n/a | Tested as unsigned |
| 10 | Low | ALU.sv:55-57 | Shifts use all 32 bits of B (B≥32 gives 0), not B[4:0] | **Not changed** to keep semantics | n/a | Tested incl. B≥32 |
| 11 | Low | register_file.sv:20-48 | No reset, so registers are X until written (tests preload hierarchically) | Kept: a 1024-flop reset is costly | n/a | Same-cycle commit/read is correctly forwarded via the ROB lookup (ooo_core.sv:232-240) |
| 12 | Low | reservation_station.sv:198 | Fixed index priority, not age order, so an older ready op can wait | Kept (age matrix not justified for 4 entries, 1 FU) | n/a | No deadlock or loss seen |
| 13 | Low | issue_unit.sv | Pure pass-through | Kept for hierarchy; `assign` form | Wires only | PASS (5/5) |
| 14 | Doc | Transcript commands.txt | The first "reservation station" block compiles register_file | None (original file untouched) | n/a | n/a |

Reviewed with no issue: blocking/non-blocking use, latches (none inferred), multiple drivers (none), width
mismatches (none significant), RAT older-commit vs newer mapping (tag compare is correct), same-cycle rename and
commit of one register (rename wins), CDB capture at dispatch, ROB tag wraparound, WAW and WAR via renaming.

## Baseline vs optimized (Icarus 12, identical workloads, same handshake TB)

Window: first instruction presented → last commit. Stall = cycles with `instr_valid && !instr_ready`.

| Workload | Instr | Base cycles | Opt cycles | Base IPC | Opt IPC | Base stalls | Opt stalls |
|---|---|---|---|---|---|---|---|
| directed_corner | 25 | 107 | 85 | 0.234 | 0.294 | 74 | 48 |
| independent_64 | 64 | 275 | 215 | 0.233 | 0.298 | 195 | 135 |
| dep_chain_64 | 64 | 322 | 323 | 0.199 | 0.198 | 234 | 233 |
| random seed1-5 (avg) | 500 | 2060 | 1589 | 0.243 | 0.315 | 1537 | 1070 |

The gain comes from finding 2 (single FU, 4 → 3 cycles per op). The serial RAW chain is bound by
result → wakeup → issue → 3-cycle latency, which is unchanged, so it shows no gain (+1 cycle, within noise of the window).
Architectural results match the reference model at every commit for both versions.

## Regression summary (results/regression_summary.txt)
- Original TBs on original RTL: 8/8 pass (149 PASS checks, 0 errors).
- Adapted TBs on `_opt` RTL: 8/8 pass (149 PASS checks, 0 errors).
- New `tb_new_core_random.sv` (directed corners, independent, chain, 5 × 500 random, final RF check, loss and
  duplication check, in-order tag check, coverage of the 3 new paths): PASS on both.

## Remaining limitations
- Findings 9 and 10 are open spec questions; semantics were intentionally not changed.
- The RF has no reset, and the RS issue order is not age-based (both by design).

## Unverified claims
- Area, timing and power: no synthesis tool was available (only Icarus was installed, in the cloud sandbox).
  Findings 1 and 5-8 hardware benefits are **expected, not measured**. Combinational depth grows slightly
  on `instr_ready` (now also depends on RS issue select and ROB commit). Not timed.

## Original file integrity
SHA-256 of all 78 pre-existing files recorded before work (`results/baseline_hashes.sha256`) and re-checked
at completion with `sha256sum -c`: **all unchanged**.
