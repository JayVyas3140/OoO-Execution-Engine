# Design, Optimization and Verification of a Simplified Out-of-Order Execution Engine

A SystemVerilog out-of-order (OoO) execution engine with register renaming, a reservation station, a reorder buffer
and in-order retirement, developed in three stages:

| Version | Directory | Status |
|---|---|---|
| Original | `rtl/`, `tb/`, `results/` (repository root) | Historical: first implementation, ModelSim-verified |
| optimized_v1 | [`optimized_v1/`](optimized_v1/) | Historical milestone: throughput and structural optimizations |
| **final_v2** | [`final_v2/`](final_v2/) | **Recommended**: oldest-first issue, defined reset state, formal properties, SKY130 synthesis |

> **Baseline note.** The root `rtl/` and `tb/` files are a different (earlier) revision from the exact baseline the
> optimizations were measured against. The root files are preserved unchanged; the exact baseline is in
> [`optimization_baseline/`](optimization_baseline/) together with a file-by-file description of the differences.
> All comparison figures below refer to that baseline, and all optimized_v1/final_v2 scripts use it automatically.

This is an educational execution engine, not a complete processor (see [Limitations](#known-limitations-and-future-work)).

## Architecture specification

| Parameter | Value |
|---|---|
| Datapath | 32-bit |
| Architectural registers | 32 (R0 reads as zero) |
| Register file | 2 read ports, 1 synchronous write port |
| Reorder buffer (ROB) | 8 entries, 3-bit tags, in-order commit |
| Reservation station (RS) | 4 entries |
| Renaming | Register Alias Table (RAT) mapping architectural registers to ROB tags |
| Execution | One non-pipelined execution unit, combinational ALU, fixed 3-cycle latency |
| Result broadcast | Single common data bus (CDB) |
| ISA | 8 register-register ops: ADD, SUB, AND, OR, XOR, SLL, SRL, SLT (no immediates, branches or memory) |
| Interface | Valid/ready instruction handshake (`instr_ready`); final_v2 adds `init_*` and `commit_*` ports |

Intentional semantics, kept in all versions: SLT is an **unsigned** compare, shifts use the full 32-bit B operand
(B ≥ 32 gives 0), ADD/SUB wrap around. Because there is a single non-pipelined 3-cycle unit, IPC is bounded at 1/3 (0.333).

### Block diagram

No architecture diagram image exists in the project; the dataflow below is derived from the RTL.

```text
 instr (op, src1, src2, dest) + valid/ready
        │
        ▼
 ┌──────────────┐  src tags   ┌──────────┐   operand values   ┌────────────────┐
 │  Dispatch    │────────────▶│   RAT    │                    │ Register File  │
 │ (ooo_core)   │◀────────────┤ arch→tag │                    │ 32 × 32-bit    │
 └──────┬───────┘             └──────────┘                    └───────▲────────┘
        │ allocate tag                                                │ commit (in order)
        ▼                                                             │
 ┌──────────────┐  ready op   ┌────────────┐   ┌──────────────────┐   │
 │ Reservation  │────────────▶│ Issue unit │──▶│ Execution unit   │   │
 │ Station (4)  │             └────────────┘   │ ALU, 3 cycles    │   │
 └──────▲───────┘                              └────────┬─────────┘   │
        │ wakeup                     CDB (tag, value)   │             │
        └───────────────────────────────────────────────┤             │
                                                        ▼             │
                                               ┌──────────────────┐   │
                                               │ Reorder Buffer(8)│───┘
                                               └──────────────────┘
```

## Repository structure

```text
OoO-Execution-Engine/
├── rtl/, tb/, results/          Original implementation (unchanged, historical)
├── Waveforms Images/            Original ModelSim waveform screenshots
├── optimization_baseline/       Exact RTL/TB the optimizations were measured against (+ difference table)
├── optimized_v1/                *_opt RTL, testbenches, regression script, review (REVIEW.md)
└── final_v2/                    Recommended implementation
    ├── rtl/                     *_v2 RTL (top: ooo_core_v2)
    ├── tb/                      Reference-model regression and directed testbenches
    ├── baseline_synth/          ooo_core_obs.sv: original core + commit ports (fair synthesis baseline)
    ├── scripts/                 Regression (bash/PowerShell/ModelSim), mutation testing, tables, baseline compare
    ├── formal/                  Yosys SAT/SMT formal scripts, wrappers, proof logs (build/)
    ├── synthesis/               Yosys + SKY130 flow, stats, timing reports, full netlists, summary tables
    ├── constraints/             ABC timing script and library notes
    ├── results/                 Canonical regression run, benchmarks, formal/mutation summaries, SHA-256 records
    └── FINAL_REPORT.md          Detailed engineering report
```

## Implementation versions

**Original** (root). Modular RTL for ALU, register file, RAT, RS, issue unit, execution unit, ROB and the integrated
core, verified with eight ModelSim testbenches (seven integration scenarios in `tb_ooo_core.sv`; transcript in
`results/`, waveforms in `Waveforms Images/`).

**optimized_v1.** Performance and structure changes, all original ports kept (see [`optimized_v1/REVIEW.md`](optimized_v1/REVIEW.md)):
- `can_accept` in the execution unit removes the idle bubble between operations (4 → 3 cycles per op, latency unchanged).
- RS slot reuse on issue and ROB allocate-while-retiring remove saturation stalls.
- RS rewritten with arrays and a single one-hot issue select (631 → 122 lines); wrap-bit ROB pointers; `$clog2` EU counter.
- New `commit_*` output ports make the core observable and synthesizable.

**final_v2** (recommended; see [`final_v2/FINAL_REPORT.md`](final_v2/FINAL_REPORT.md)):
- **Oldest-first issue** via a 4×4 age matrix in the RS (`AGE_ORDER=1`; `0` keeps fixed priority). Removes the
  ready-instruction bypass measured in the original and v1 (max 7 bypasses → 0).
- **Defined register state after reset**: a 32-bit `written` vector masks unwritten registers to 0 (32 FF instead of
  1024 resettable FF), plus an `init_*` port to load architectural registers.
- `instr_ready` held low during reset and while an init drains; `commit_*` outputs.
- Embedded formal properties (`` `ifdef FORMAL ``) in the ROB, RAT, RS, execution unit, register file and core.

## Performance comparison

Identical instruction streams; cycles measured from first instruction presented to last commit
(Icarus Verilog 12, canonical run [`final_v2/results/run_20261209T183726Z/`](final_v2/results/run_20261209T183726Z/)).

| Workload | Instr | Original cycles / IPC | v1 cycles / IPC | v2 cycles / IPC | v2 cycle reduction vs original |
|---|---|---|---|---|---|
| **Random, 10 seeds × 1000** | 10 000 | 41 196 / 0.243 | 31 552 / 0.317 | 30 338 / 0.330 | **26.4 %** |
| independent_200 | 200 | 855 / 0.234 | 651 / 0.307 | 604 / 0.331 | 29.4 % |
| mixed_dep_200 | 200 | 830 / 0.241 | 656 / 0.305 | 606 / 0.330 | 27.0 % |
| saturation_300 | 300 | 1 283 / 0.234 | 975 / 0.308 | 904 / 0.332 | 29.5 % |
| alu_boundary | 1 152 | 4 904 / 0.235 | 3 726 / 0.309 | 3 460 / 0.333 | 29.4 % |
| serial_chain_200 | 200 | 1 002 / 0.200 | 1 002 / 0.200 | 1 002 / 0.200 | 0 % (latency-bound) |

On the 10 000-instruction random workload, final_v2 has **35.8 % higher IPC** than the original (0.330 vs 0.243) and
3.8 % fewer cycles than v1. Execution-unit utilization rises from 0.70–0.73 (original) to 0.97–1.00 (v2), i.e. v2
operates at the single-unit ceiling.

**IPC is not throughput.** IPC is cycles-per-instruction behaviour only. Real throughput is IPC × clock frequency, and
clock frequency has not been signed off (see [Timing](#preliminary-timing-results-and-limitations)).

Full tables (all workloads, stalls, ROB/RS occupancy): [`final_v2/results/run_20261209T183726Z/tables.md`](final_v2/results/run_20261209T183726Z/tables.md),
[`bench.csv`](final_v2/results/run_20261209T183726Z/bench.csv).

## Functional verification

- **31 regression tests, 0 failures** across original, v1, v2 and v2 with fixed-priority RS
  ([`summary.tsv`](final_v2/results/run_20261209T183726Z/summary.tsv)).
- Original unit and integration testbenches re-run on every version (v2 core via an init-port preload copy).
- `tb_final_core`: an independent behavioural reference model checks every commit (order, tag, destination, value),
  the final register file, and instruction loss/duplication; 10 random seeds × 1000 instructions, directed hazards,
  benchmarks, ALU boundary values; invariant monitors run every cycle.
- v2-only: reset during idle/active EU/full RS/full ROB/pending dependencies, init-port programs, oldest-first ordering.
- `tb_obs_equiv`: original core vs `ooo_core_obs` in lock-step for 20 000 cycles (validates the synthesis baseline).
- **Mutation testing: 10/10 injected bugs detected** ([`mutation_summary.tsv`](final_v2/results/mutation_summary.tsv));
  two of them (ROB overflow, entry staying busy) are caught only by unit tests or formal checks.
- The regression script fails on compile errors, timeouts, missing `$finish`, any FAIL/ERROR line or a changed PASS
  count; a negative test confirms a non-zero exit with an injected bug.

## Formal verification

Yosys 0.33 SAT engine (BMC from reset + k-induction); summary in
[`final_v2/results/formal_sat_summary.tsv`](final_v2/results/formal_sat_summary.tsv), logs in `final_v2/formal/build/`.

| Target | Result |
|---|---|
| Reorder buffer | BMC depth 30, **proven** by induction (environment assumption on CDB results) |
| RAT | BMC depth 30, **proven** by induction |
| Reservation station (oldest-first and fixed-priority) | BMC depth 30, **proven** by induction |
| Execution unit | BMC depth 30, **proven** by induction |
| Register file | BMC depth 20, **proven** by induction |
| ALU | **Combinational equivalence proven**: original ≡ v1 ≡ v2 |
| Integrated core `ooo_core_v2` | **Bounded only, depth 12** (depth 16 timed out); no induction |

These are **module-level control properties**. They are not a proof of full-core functional correctness: data values
are checked by simulation, the core is verified only to a 12-cycle bound, and liveness is not proven.

## SKY130 synthesis results

Yosys 0.33 + ABC, `sky130_fd_sc_hd` tt_025C_1v80, identical script for all designs
([`final_v2/synthesis/synth_summary.md`](final_v2/synthesis/synth_summary.md)). The original is synthesized as
`ooo_core_obs` (original core + commit output ports, proven lock-step equivalent in simulation) because the
original core has no data outputs and would otherwise be optimized away.

| Design | Flip-flops | SKY130 cells | Cell area (µm²) |
|---|---|---|---|
| Original (obs) | 1 932 | 10 200 | 95 654 |
| optimized_v1 | 1 900 | 9 671 | 93 961 |
| **final_v2** | 1 944 | 9 857 | **95 489** |
| final_v2, fixed-priority RS | 1 932 | 9 808 | 95 398 |

Area is the **sum of standard-cell areas, pre-layout** (no wiring, clock tree, placement utilization or I/O). It is
not physical silicon area. final_v2 is 0.2 % smaller than the original and 1.6 % larger than v1 (age matrix and
`written` vector).

## Preliminary timing results and limitations

ABC `stime` on the mapped netlist: longest combinational path, no wire load, no clock constraint. **This is not
static timing analysis** (OpenSTA was unavailable) and gives no WNS/TNS or sign-off frequency.

| Path | Original | v1 | v2 |
|---|---|---|---|
| Full core, longest path (ps) | 10 174 | 6 088 | 6 296 |
| `instr_ready` control cone (ps) | 3 346 | 2 755 | 2 525 |
| ALU alone (ps) | 6 044 | 6 044 | 6 036 |

In every design the longest path is the 32-bit adder in the ALU. The larger original figure is a different ABC
mapping of the same adder (alone it maps at 6.04 ns), not a control-path difference. The optimized control paths are
not critical. Treat these numbers as relative, low-confidence estimates.

## Compilation and regression

Requirements: Icarus Verilog ≥ 12 (`-g2012`); Yosys ≥ 0.33 for formal and synthesis; the SKY130 liberty file for
synthesis (not bundled, see [`final_v2/constraints/README.md`](final_v2/constraints/README.md)).

**final_v2 core only** (from `final_v2/`):

```bash
iverilog -g2012 -DIMPL_V2 -s tb_final_core -o v2.vvp rtl/*.sv tb/tb_final_core.sv && vvp -n v2.vvp
```

**Full regression, mutation, formal and synthesis.** All scripts resolve paths from their own location, so they can
be run from any directory of a fresh clone. The original design is taken from `optimization_baseline/` (the exact,
hash-verified baseline; override with `OOO_BASELINE=/path/to/dir-with-rtl-and-tb`); optimized_v1 and final_v2 use
their own RTL and testbenches. No files need to be copied or moved.

```bash
git clone https://github.com/JayVyas3140/OoO-Execution-Engine.git && cd OoO-Execution-Engine
bash final_v2/scripts/verify_baseline.sh             # 16 x OK against the recorded SHA-256 hashes
bash final_v2/scripts/run_regression.sh              # base, v1, v2, v2age0; exit code = number of failed tests
bash final_v2/scripts/run_regression.sh -i v2        # one design only
bash final_v2/scripts/mutation_check.sh              # 10 injected bugs, all must be detected
bash final_v2/formal/run_formal_sat.sh               # BMC + induction
bash final_v2/formal/alu_equiv.sh                    # ALU equivalence: baseline == v1 == v2
LIB=/path/to/sky130_fd_sc_hd__tt_025C_1v80.lib bash final_v2/synthesis/run_synth.sh
python3 final_v2/scripts/compare_baseline.py <dir-or-zip>   # compare baseline with another copy
bash optimized_v1/scripts/run_regression.sh          # v1 regression
```

Each final_v2 regression or mutation run writes a new timestamped directory under `final_v2/results/` (ignored by
Git; only the canonical run is tracked). The optimized_v1 script rewrites its logs in `optimized_v1/results/`;
use `git restore optimized_v1/results` to return to the recorded logs. Formal and synthesis scripts write into
`final_v2/formal/build/` and `final_v2/synthesis/out/`, replacing the recorded logs of the same name.

Windows (PowerShell) and ModelSim scripts are provided in `final_v2/scripts/` but have **not** been executed; see
[`final_v2/README.md`](final_v2/README.md) for commands and constructs that older simulators may reject.

**Original implementation (ModelSim):** compile `rtl/*.sv` and the chosen testbench from `tb/`, then run
`tb_ooo_core` (or a unit testbench) to completion and inspect the transcript.

## Detailed reports

- [`final_v2/FINAL_REPORT.md`](final_v2/FINAL_REPORT.md): architecture, changes, verification, formal, synthesis, timing, limitations
- [`final_v2/README.md`](final_v2/README.md): final_v2 usage and tool notes
- [`optimized_v1/REVIEW.md`](optimized_v1/REVIEW.md): design review and v1 optimizations
- [`optimization_baseline/README.md`](optimization_baseline/README.md): baseline hashes and revision differences
- SHA-256 records: [`final_v2/results/baseline_rtl_tb_raw.sha256`](final_v2/results/baseline_rtl_tb_raw.sha256),
  [`baseline_rtl_tb_normalized_lf.sha256`](final_v2/results/baseline_rtl_tb_normalized_lf.sha256),
  [`optimized_v1/results/baseline_hashes.sha256`](optimized_v1/results/baseline_hashes.sha256)

`final_v2/MANIFEST.txt` lists the original delivery archive; regenerable files it names (compiled images, superseded
run and mutation directories, SMT2 models, intermediate netlists) are intentionally not committed.

## Known limitations and future work

- Not a processor: no fetch/decode, immediates, branches, speculation recovery, memory or caches.
- One non-pipelined execution unit caps IPC at 0.333; v2 is already at ~0.33. Further gains need a pipelined or
  additional functional unit and multiple CDBs.
- Formal: module-level proofs only; integrated core bounded to 12 cycles; data values and liveness not proven formally.
- Timing: ABC combinational estimates only; no OpenSTA, no clock constraints, no sign-off.
- No power analysis, floorplanning, place-and-route, RTL-to-GDSII flow or fabrication.
- Area is pre-layout standard-cell area.
- Simulation results use Icarus Verilog 12; ModelSim and PowerShell flows for v1/v2 are unverified.
- v2 changes reset behaviour (registers read 0 after reset) and adds `init_*`/`commit_*` ports.

Future work: OpenSTA with clock constraints, OpenLane place-and-route, power estimation, unbounded core-level proofs,
a pipelined ALU or second execution unit.

## Tools

SystemVerilog; ModelSim-Altera 10.0c / Quartus II 11.1 (original); Icarus Verilog 12.0; Yosys 0.33 + ABC; SkyWater SKY130 `sky130_fd_sc_hd`.

## Author

Jay Vyas  
Electronics and Communication Engineering | Digital Design | SystemVerilog | Functional Verification
