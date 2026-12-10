`timescale 1ns/1ps
// Self-checking integrated regression with an architectural reference model.
// Same file runs on the original core (-DBASELINE) and on ooo_core_opt.
// Workloads: directed corner cases, independent stream, dependency chain,
// and seeded random streams over a small register set (heavy RAW/WAW/WAR,
// r0 as src/dest, all 8 opcodes, ROB wraparound, RS/ROB saturation).
// Checks every commit (order, dest, value), final RF state, instruction
// loss/duplication; reports cycles, IPC and input stall cycles.
module tb_new_core_random;
    localparam int MAXN = 600;
    logic clk = 0, reset = 1, instr_valid = 0, instr_ready;
    logic [2:0] instr_opcode = 0;
    logic [4:0] instr_src1 = 0, instr_src2 = 0, instr_dest = 0;
    always #5 clk = ~clk;

`ifdef BASELINE
    ooo_core dut (.*);
`else
    logic cv; logic [4:0] cd; logic [31:0] cval; logic [2:0] ct;
    ooo_core_opt dut (.*, .commit_valid(cv), .commit_dest(cd),
                      .commit_value(cval), .commit_tag(ct));
`endif

    // Program and reference model.
    logic [2:0]  p_op [0:MAXN-1];
    logic [4:0]  p_s1 [0:MAXN-1], p_s2 [0:MAXN-1], p_d [0:MAXN-1];
    logic [31:0] exp_val [0:MAXN-1];
    logic [31:0] arch [0:31];
    int n, ncommit, errors, total_err, cycles, stalls, started;

    function automatic logic [31:0] alu_ref(input logic [2:0] op, input logic [31:0] a, b);
        case (op)
            3'd0: return a + b;   3'd1: return a - b;
            3'd2: return a & b;   3'd3: return a | b;
            3'd4: return a ^ b;   3'd5: return a << b;
            3'd6: return a >> b;  default: return (a < b) ? 32'd1 : 32'd0;
        endcase
    endfunction

    // Deterministic LCG (simulator-independent, reproducible).
    int unsigned rng;
    function automatic int unsigned rnd(); rng = rng * 32'd1664525 + 32'd1013904223; return rng ^ (rng >> 16); endfunction

    task automatic add(input logic [2:0] op, input logic [4:0] s1, s2, d);
        p_op[n] = op; p_s1[n] = s1; p_s2[n] = s2; p_d[n] = d; n++;
    endtask

`ifndef BASELINE
    // Coverage of the new simultaneous-event paths (must be hit).
    int cov_rob_full_alloc, cov_rs_full_reuse, cov_eu_back2back;
    always @(negedge clk) if (!reset) begin
        if (dut.rob_full && dut.rob_commit_enable && dut.rob_allocate_valid) cov_rob_full_alloc++;
        if (&dut.rs.busy && dut.rs_issue_enable && dut.rob_allocate_valid) cov_rs_full_reuse++;
        if (dut.execution_busy && dut.issue_enable) cov_eu_back2back++;
    end
`endif

    // Commit monitor (commit outputs are stable in the low clock phase).
    always @(negedge clk) if (!reset) begin
        if (started) cycles++;
        if (instr_valid && !instr_ready) stalls++;
        if (dut.rob_commit_enable === 1'b1) begin
            if (ncommit >= n) begin
                $display("ERROR: extra commit (duplication) tag=%0d", dut.rob_commit_tag); errors++;
            end else if (dut.rob_commit_dest !== p_d[ncommit] ||
                         dut.rob_commit_value !== exp_val[ncommit] ||
                         dut.rob_commit_tag !== ncommit[2:0]) begin
                $display("ERROR: commit #%0d got tag=%0d R%0d=%0h exp tag=%0d R%0d=%0h",
                         ncommit, dut.rob_commit_tag, dut.rob_commit_dest, dut.rob_commit_value,
                         ncommit[2:0], p_d[ncommit], exp_val[ncommit]);
                errors++;
            end
            ncommit++;
        end
    end

    task automatic run_prog(input string name, input int seed);
        int i, acc, to; logic [31:0] init [0:31];
        // Reset, preload RF (mix of small and large values for shifts/SLT).
        reset = 1; instr_valid = 0; repeat (2) @(posedge clk); #1;
        rng = seed;
        for (i = 0; i < 32; i++) begin
            init[i] = (i % 3 == 0) ? rnd() % 40 : rnd();
            if (i == 0) init[i] = 0;
            arch[i] = init[i];
            dut.rf.registers[i] = init[i];
        end
        for (i = 0; i < n; i++) begin
            exp_val[i] = alu_ref(p_op[i], arch[p_s1[i]], arch[p_s2[i]]);
            if (p_d[i] != 0) arch[p_d[i]] = exp_val[i];
        end
        ncommit = 0; errors = 0; cycles = 0; stalls = 0; started = 0;
        reset = 0; @(posedge clk); #1;
        // Drive with valid/ready handshake.
        i = 0; to = 0;
        while (i < n) begin
            @(negedge clk);
            started = 1;
            instr_valid = 1; instr_opcode = p_op[i]; instr_src1 = p_s1[i];
            instr_src2 = p_s2[i]; instr_dest = p_d[i];
            #1 acc = instr_ready;
            @(posedge clk); #1;
            if (acc) i++;
        end
        @(negedge clk); instr_valid = 0;
        while (ncommit < n && to < 20 * n + 100) begin @(negedge clk); to++; end
        @(posedge clk); #1;
        if (ncommit != n) begin $display("ERROR: %s lost instructions: %0d/%0d committed", name, ncommit, n); errors++; end
        for (i = 1; i < 32; i++)
            if (dut.rf.registers[i] !== arch[i]) begin
                $display("ERROR: %s final R%0d=%0h exp %0h", name, i, dut.rf.registers[i], arch[i]); errors++;
            end
        $display("%s %s: instr=%0d cycles=%0d IPC=%0.3f CPI=%0.3f input_stall_cycles=%0d",
                 errors ? "FAIL" : "PASS", name, n, cycles, real'(n) / cycles, real'(cycles) / n, stalls);
        total_err += errors;
    endtask

    initial begin
        int s, k;
        total_err = 0;
        // 1. Directed: every opcode incl. shift >= 32 and unsigned SLT,
        //    r0 as dest and source, WAR, WAW, same-cycle commit/read.
        n = 0;
        for (k = 0; k < 8; k++) add(k, 3, 1, 5'd10 + k);       // R3 small, R1 large
        for (k = 0; k < 8; k++) add(k, 1, 3, 5'd18 + k);
        add(0, 1, 2, 0);  add(0, 0, 0, 4);  add(1, 0, 1, 5);   // r0 dest/src
        add(0, 6, 7, 8);  add(0, 9, 9, 6);  add(0, 6, 8, 9);   // WAR on R6, RAW on R6/R8
        add(0, 2, 2, 7);  add(1, 7, 2, 7);  add(4, 7, 7, 7);   // WAW chain on R7
        run_prog("directed_corner", 11);
        // 2. 64 independent instructions.
        n = 0; for (k = 0; k < 64; k++) add(k % 8, 1 + k % 5, 6 + k % 5, 11 + k % 20);
        run_prog("independent_64", 3);
        // 3. 64-deep RAW dependency chain.
        n = 0; for (k = 0; k < 64; k++) add(k % 2, 5, 2, 5);
        run_prog("dep_chain_64", 5);
        // 4. Random streams, registers 0..7 for dense hazards.
        for (s = 1; s <= 5; s++) begin
            rng = 1000 + s; n = 0;
            for (k = 0; k < 500; k++) add(rnd() % 8, rnd() % 8, rnd() % 8, rnd() % 8);
            run_prog($sformatf("random_seed%0d", s), s);
        end
`ifndef BASELINE
        $display("COVERAGE: rob_full_alloc=%0d rs_full_slot_reuse=%0d eu_back_to_back=%0d",
                 cov_rob_full_alloc, cov_rs_full_reuse, cov_eu_back2back);
        if (cov_rob_full_alloc == 0 || cov_rs_full_reuse == 0 || cov_eu_back2back == 0) begin
            $display("ERROR: coverage hole on new optimized paths"); total_err++;
        end
`endif
        if (total_err == 0) $display("PASS: ALL NEW CORE TESTS");
        else $display("FAIL: %0d errors", total_err);
        $finish;
    end
    initial begin #2_000_000; $display("ERROR: global TIMEOUT"); $finish; end
endmodule
