# FINAL_REPORT: OoO Execution Engine, final_v2

Status legend: PASS = executed and passed here; PROVEN = formal proof (induction); BOUNDED = BMC only; **BLOCKED** = not possible here; UNVERIFIED = not run.
All numbers come from logs in this package (`results/run_20261209T183726Z/` is the canonical full regression; see `results/canonical_run.txt`).

## 1. Baseline identification (Phase 1)
| Item | Finding |
|---|---|
| Baseline used (all comparisons) | Project folder `OoO-Execution-Engine/{rtl,tb}` as uploaded 2026-12-09 16:40 UTC (8 RTL + 8 TB files, CRLF text). SHA-256 list: `results/baseline_rtl_tb_raw.sha256` (+ LF-normalised: `..._normalized_lf.sha256`). Same files the first optimization hashed (78-file list in `optimized_v1/results/baseline_hashes.sha256`, still verifies today). |
| External `OoO-Execution-Engine.zip` | **BLOCKED: not present in the sandbox** (not in project files or uploads), so the reported hash mismatch could not be reproduced or explained. Not guessed. `OoO_optimized_v1.zip` is present and byte-identical to the `optimized_v1/` folder (85 entries). |
| How to resolve | `python3 scripts/compare_baseline.py <zip-or-folder>` classifies every rtl/tb file as identical / line-endings only / whitespace only / comments only / functional. If it reports FUNCTIONAL, the ZIP is a different revision and the numbers below apply to the folder baseline only. (Tool self-tested on a CRLF→LF copy and a functional edit.) |
| Previous claims | Reproduced on this baseline: random 10×1000 instr. base 41196 cycles / IPC 0.243 → optimized_v1 31552 / 0.317 (-23.4 % cycles), latency still 3. The earlier 0.243 → 0.315 claim holds. |

## 2. Architecture (confirmed from source)
32-bit datapath; 32 arch regs, R0 hardwired 0; 8-entry ROB (3-bit tags); 4-entry RS; one combinational ALU in a non-pipelined unit,
3-cycle latency (accept at edge e, result on the CDB 4 cycles after the accept cycle); one CDB; RAT renaming; OoO issue, in-order commit.
ISA: 8 register-register ops (ADD SUB AND OR XOR SLL SRL SLT), no immediates/branches/memory.
**Intentional project semantics (kept, documented in `alu_v2.sv`):** SLT is unsigned; shifts use the full 32-bit B (B ≥ 32 gives 0); ADD/SUB wrap.
A single 3-cycle non-pipelined unit bounds IPC at 1/3 (0.333).

## 3. RTL changes in final_v2 (vs original; v1 = optimized_v1)
| Module | Change | Why / effect |
|---|---|---|
| execution_unit_v2 | `can_accept` (idle or last cycle), `$clog2` counter (kept from v1) | no idle bubble: 4 → 3 cycles per op; latency unchanged. Formal: result exactly 3+1 cycles after accept |
| reservation_station_v2 | **oldest-first issue via 4×4 age matrix** (`AGE_ORDER=1`, `0` = original fixed priority); slot reuse on issue (from v1) | removes starvation (sec. 6.2). +12 FF |
| register_file_v2 | **`written` vector + reset**: unwritten regs read 0 after reset; data array not reset | defines register state at reset for 32 FF instead of 1024 resettable FF (sec. 6.1) |
| ooo_core_v2 | **`init_*` port** (`init_valid/ready/addr/data`) to load registers; `instr_ready` low during reset and while an init drains; `commit_*` outputs | ISA cannot create non-zero values from zero registers, so an architectural load path is required |
| reorder_buffer_v2 | wrap-bit pointers (v1), commit_dest/value no longer ANDed with commit_enable | -37 AND gates; value valid only with `commit_valid` |
| rat_v2, issue_unit_v2, alu_v2 | functionally = v1 / original (ALU proven equal) | rat resets only the valid vector |
Interface changes: `ooo_core_v2` adds init_* in, commit_* out; `register_file_v2` adds `reset`; EU adds `can_accept`. Behaviour change: after reset all registers read 0 (original: undefined).

## 4. Verification results (Icarus Verilog 12.0, `results/run_20261209T183726Z/summary.tsv`)
| Suite | base (orig.) | v1 | v2 (oldest-first) | v2age0 |
|---|---|---|---|---|
| Original unit TBs: alu, rat, rs, rob, issue, exec (90 checks) | PASS | PASS | PASS | n/a |
| Original `tb_ooo_core` (52 checks; v2 via init-port preload copy) | PASS | PASS | PASS | n/a |
| Original `tb_register_file` (7) / `tb_register_file_v2` (new, 72 internal checks) | PASS | PASS | PASS | n/a |
| `tb_final_core`: directed hazards, 10 random seeds × 1000 instr (5 dense-8 regs, 5 wide-32), benches, ALU boundary | PASS | PASS | PASS | PASS |
| v2-only: init-from-reset (4 progs), reset idle / active EU / RS full / ROB full / pending deps, recovery programs | n/a | n/a | PASS | PASS |
| `tb_rs_age_v2` (oldest-first vs fixed order) | n/a | n/a | PASS | PASS (fixed order expected) |
| `tb_obs_equiv` (original core vs `ooo_core_obs`, 20 000 cycles lock-step, 4823 commits, with resets) | PASS | | | |
Total: 31 tests, 0 failures, exit code 0. Repeat run gives identical cycle counts (deterministic).
- **Reference model:** independent behavioural model checks *every* commit (order, tag, dest, value), final register file, loss/duplication. Seeds: programs 1..10 (random), register values 101..110, benches 21..26, directed 31, reset 40..44 / 60..64 (constants in TB).
- **Invariant monitors (every cycle, base/v1/v2):** RAT valid ⇔ in-flight writer and tag = newest producer (older commit cannot clear newer mapping); RS waits only on in-flight incomplete tags (v1/v2); RS issues only ready entries; EU accept rule; ROB occupancy ≤ 8; no commit when empty.
- **ALU boundary** (1152 instr: all 8 ops × 12 operands incl. 0, 1, 31, 32, 33, 64, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0x80000001): PASS on all three; confirms unsigned SLT, full-width shifts, wraparound.
- **Simultaneous events** (v2 counts over the run, all > 0): RS full+issue+alloc 14 476; ROB full+retire+alloc 39; EU complete+accept 14 222; CDB+alloc 22; RAT rename+commit same reg 354; commit+operand read 473. ROB full is rare in v2 (age order keeps ROB shallow); v2age0 hits it 7 906 times.
- **Regression infrastructure:** compile errors, simulator rc≠0, timeout, missing `$finish`, any ERROR/FAIL/TIMEOUT line, `TB_RESULT: FAIL`, or PASS-count different from baseline for the same unit TB ⇒ FAIL and non-zero exit. Negative test: with injected bug M7 the script exits 1 (`results/negative_test_note.txt`). Original TB files are never written; adapted TB copies go to the per-run `tbgen/`; each run has its own directory and tool versions.
- **Mutation check** (10 injected bugs in a copy of v2 RTL): 10/10 KILLED (`results/mutation_summary.tsv`); M9 (entry stays busy after commit) is invisible to simulation and caught only by formal; M2 (ROB overflow) is masked in the core by `instr_ready` and caught by the ROB unit TB and formal.

## 5. Formal verification (Yosys 0.33 SAT engine; SymbiYosys not available)
Properties are `assert`s in the RTL under `` `ifdef FORMAL``; BMC starts from the reset state; `-set-assumes`.
| Target | Properties | Result |
|---|---|---|
| ROB | occupancy ≤ 8; invalid entry cannot retire; no alloc into full without retire; full+alloc+retire keeps occupancy; head advances 1 per retire (in-order); entry retired once; busy = head..tail-1; reset empties | BMC depth 30 + **PROVEN** (induction length 2). Env assumption: CDB result only for busy, incomplete entry |
| RAT | older commit cannot clear newer mapping; matching commit clears; rename wins over same-cycle commit; reset clears | BMC 30 + **PROVEN** (len 2) |
| RS (oldest-first and fixed-priority) | issue only if allowed and operands resolved; ≤ 1 issue; ready entry never left idle; alloc one-hot to a free slot; age matrix total order + transitive; oldest-ready-first; reset clears | BMC 30 + **PROVEN** (len 2), both variants |
| Execution unit | busy exactly 3 cycles; result 3+1 cycles after accept; accept only if `can_accept`; in-flight instruction never overwritten; reset | BMC 30 + **PROVEN** (len 3) |
| Register file | R0 reads 0; all registers read 0 after reset | BMC 20 + **PROVEN** (len 1) |
| ooo_core_v2 (flattened, all submodule props asserted, no env assumptions) | accepted ⇒ allocated in ROB+RS (no loss); init and commit never collide; no accept during reset; reset invalidates ROB/EU/CDB; env assumptions of ROB/RS hold | **BOUNDED, depth 12 only** (depth 16 timed out after 280 s); no induction |
| ALU | combinational equivalence original ≡ alu_opt ≡ alu_v2 (SAT miter) | **PROVEN equal** (only module with formal equivalence) |
Limits: control properties only (data values are checked by simulation, not formally); z3 and cvc4 (SMT route, `run_formal.sh`) proved rob/rat/rf/eu but did not terminate on RS/core, so the SAT engine is primary; no full-core proof, no liveness. RAT-vs-in-flight-writer and RS-vs-ROB tag consistency (cross-module) are checked by simulation monitors only.

## 6. Engineering issues
### 6.1 Register file initialization
Registers cannot be initialized via instructions (no immediates; every op on zero registers yields 0, SLT 0<0 = 0). Original RF has no reset (X until written; testbenches write `dut.rf.registers` hierarchically).
Chosen: 32-bit `written` vector (reset) masks reads to 0 + `init_*` port in the core, accepted only when the ROB is empty. Tests: zero-after-reset program, init-port basic (incl. write to R0 ignored), init asserted while instructions are in flight (older ones see old value), R0 reads zero. Cost: +32 FF, read-mask gating, `init` write mux (net area in sec. 8).
### 6.2 RS starvation
Original/v1: lowest-index priority and lowest-free allocation let new ready ops in low slots bypass older ready ops in high slots. Measured **max ready-bypass = 7** (= ROB depth - 1) on every workload except the serial chain, for base and v1; v2: **0**. It is bounded (not infinite) only because a stuck ROB head fills the 8-entry ROB and stops dispatch. Effect: ROB average occupancy 6.7-7.6 (base/v1) vs 5.4-6.0 (v2), and head-of-ROB delay. Fix: age matrix (12 FF, ~+0.1 % area, no new critical path: instr_ready cone is faster, sec. 9).
### 6.3 Reset and recovery (v2)
Reset during idle / active EU / full RS / full ROB / pending dependencies: no pre-reset commit or CDB activity for 30 cycles, ROB/RS/RAT/EU/RF-valid all cleared, `instr_ready`=0 while reset is high, registers read 0, and a fresh program after reset matches the reference model. The RF data array is not reset (masked by `written`).
(Original and v1 do not clear the RF on reset; not tested there.)

## 7. Performance (identical streams, window = first instruction presented → last commit; `results/<run>/bench.csv`, `tables.md`)
IPC = instr/cycles, CPI = cycles/instr. Cycle reduction % = (baseline - new)/baseline × 100.
| Workload | instr | base cyc | v1 cyc | v2 cyc | v1 vs base | v2 vs base | v2 vs v1 | IPC base / v1 / v2 |
|---|---|---|---|---|---|---|---|---|
| independent_200 | 200 | 855 | 651 | 604 | 23.9 % | 29.4 % | 7.2 % | 0.234 / 0.307 / 0.331 |
| serial_chain_200 | 200 | 1002 | 1002 | 1002 | 0 % | 0 % | 0 % | 0.200 / 0.200 / 0.200 |
| mixed_dep_200 | 200 | 830 | 656 | 606 | 21.0 % | 27.0 % | 7.6 % | 0.241 / 0.305 / 0.330 |
| saturation_300 | 300 | 1283 | 975 | 904 | 24.0 % | 29.5 % | 7.3 % | 0.234 / 0.308 / 0.332 |
| starve_adversary_65 | 65 | 277 | 219 | 201 | 20.9 % | 27.4 % | 8.2 % | 0.235 / 0.297 / 0.323 |
| directed_hazards | 15 | 64 | 51 | 49 | 20.3 % | 23.4 % | 3.9 % | 0.234 / 0.294 / 0.306 |
| alu_boundary | 1152 | 4904 | 3726 | 3460 | 24.0 % | 29.4 % | 7.1 % | 0.235 / 0.309 / 0.333 |
| random 10 × 1000 (total) | 10000 | 41196 | 31552 | 30338 | 23.4 % | 26.4 % | 3.8 % | 0.243 / 0.317 / 0.330 |
Stall cycles (input held by `instr_ready`=0), random_dense_1000: base 3124, v1 2156, v2 2043. Execution-unit utilization: base 0.70-0.73, v1 0.92-0.96, v2 0.97-1.00 (v2 is at the single-EU ceiling; the serial chain is latency-bound at 5 cycles/instr in all designs).
ROB/RS average occupancy and EU utilization for every workload: `results/run_20261209T183726Z/bench.csv`.

## 8. Synthesis (Yosys 0.33 + ABC, sky130_fd_sc_hd tt_025C_1v80, identical script `constraints/abc_timing.script`, D=3000 ps; `synthesis/synth_summary.md`)
Fair baseline: `ooo_core_obs` (original core + 4 commit output ports, lock-step equal to the original). Generic synthesis ≠ silicon area; "area" below is **sum of sky130 cell areas, pre-layout, no wires/clock tree**.
| design | generic cells | FF | LUT4 (abc -lut 4) | sky130 cells | comb cells | mux2/mux4 cells | cell area µm² |
|---|---|---|---|---|---|---|---|
| base (obs) | 10150 | 1932 | 4069 | 10200 | 8268 | 1025 | 95 654 |
| v1 | 8933 | 1900 | 3743 | 9671 | 7771 | 1441 | 93 961 |
| v2 | 10166 | 1944 | 3831 | 9857 | 7913 | 1447 | 95 489 |
| v2 age0 | 10125 | 1932 | 3817 | 9808 | 7876 | 1508 | 95 398 |
v2 vs base: -0.2 % area, +12 FF, -238 LUT4 (-5.8 %). v2 vs v1: +1.6 % area (+32 `written` FF, +12 age-matrix FF, init write mux). Age matrix alone (v2 vs v2age0): +91 µm² (+0.1 %), +12 FF.
Generic mux counts differ between designs ($_MUX_ 5519 base vs ~4018 v2) because mux trees are re-expressed; read the sky130 columns.
## 9. Static timing (**pre-layout ABC `stime`, not OpenSTA**: OpenSTA could not be installed, github.com is blocked in the sandbox)
Delay = longest combinational path, no wire load, no clk→Q/setup, same library/script for all. Treat as relative, low-confidence.
| Scope | base | v1 | v2 | v2 age0 |
|---|---|---|---|---|
| Full core, longest path (ps) | 10 174 | 6 088 | 6 296 | 6 276 |
| `instr_ready` cone (ps) | 3 346 | 2 755 | 2 525 | 2 685 |
| ALU alone (ps) | 6 044 | 6 044 | 6 036 | n/a |
All full-core critical paths start at the EU operand registers and run through the **32-bit adder** (ripple carry chain in the mapped netlist), identical logic in all designs; the 10.2 ns base figure is a different ABC carry-chain mapping of that same adder (alone it maps at 6.04 ns), not a control-path effect. Answer to the question asked: the optimized same-cycle control paths (`instr_ready`, RS select, ROB commit/alloc, `can_accept`, CDB bypass) are **not** the critical path (≈2.5-2.8 ns vs ≈6 ns); in this estimate they do not reduce fmax. WNS/TNS not computed (no clock constraint in ABC). Post-layout timing: not done.
Throughput = IPC × fmax (random 10×1000, MIPS-equivalent, comb-only fmax): raw ABC delays base 23.9, v1 52.1, v2 52.4; with the common ALU-limited 6.04 ns path (same RTL adder) base 40.2, v1 52.4, v2 54.5. Because the base figure depends on ABC mapping luck, the second row is the fairer reading: v2 ≈ +36 % over base, +4 % over v1 (IPC-driven).
## 10. Power: **BLOCKED**. No OpenSTA/power tool, no switching-activity flow. Power and energy/instruction are unverified; no numbers given.

## 11. Known limitations / open items
- Baseline ZIP mismatch unresolved (ZIP unavailable); run `compare_baseline.py` on it.
- ModelSim 10.0c, PowerShell script, Windows flow: **UNVERIFIED** (not available here); Icarus 12 only. See README for risky constructs.
- Core formal is depth-12 BOUNDED; module properties are proven under stated assumptions; data values not formally verified.
- No STA sign-off, power, or physical design. Area is pre-layout cell area.
- v2 register file differs from original reset behaviour; the original `tb_register_file` does not apply to it (replaced by `tb_register_file_v2`).
- ROB-full + retire + alloc is a rare state in v2 (39 events in the regression) though proven safe by formal.
- Fixed-priority RS remains available (`AGE_ORDER=0`) and passes all tests/proofs.

## 12. Original file integrity
All 158 pre-existing files (original project incl. `optimized_v1/` and `OoO_optimized_v1.zip`) hashed before work (`results/preexisting_hashes.sha256`) and re-verified at the end with `sha256sum -c`: **Result: all 158 files unchanged, no files added or removed outside `final_v2/`** (checked after the last run).
