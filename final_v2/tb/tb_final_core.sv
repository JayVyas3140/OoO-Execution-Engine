`timescale 1ns/1ps
// Final integrated regression. One file, three implementations:
//   -DIMPL_BASE  original ooo_core (supplied baseline, unmodified RTL)
//   -DIMPL_V1    optimized_v1 ooo_core_opt
//   -DIMPL_V2    final_v2 ooo_core_v2   (add -DAGE0 for fixed-priority RS)
// Independent architectural reference model checks EVERY commit (order,
// tag, dest, value), final RF, loss/duplication, RAT/RS/ROB invariants.
// Seeds are fixed (LCG), output: PASS/FAIL lines + BENCH,... CSV lines.
module tb_final_core;
`ifdef IMPL_BASE
    localparam string IMPL = "base";
`elsif IMPL_V1
    localparam string IMPL = "v1";
`else
    localparam string IMPL = "v2";
`endif
    localparam int MAXN = 1300;
    logic clk = 0, reset = 1, instr_valid = 0, instr_ready;
    logic [2:0] instr_opcode = 0;
    logic [4:0] instr_src1 = 0, instr_src2 = 0, instr_dest = 0;
    logic init_valid = 0, init_ready; logic [4:0] init_addr = 0; logic [31:0] init_data = 0;
    logic cv; logic [4:0] cd; logic [31:0] cval; logic [2:0] ct;
    always #5 clk = ~clk;

`ifdef IMPL_BASE
    ooo_core dut (.clk, .reset, .instr_valid, .instr_ready, .instr_opcode, .instr_src1, .instr_src2, .instr_dest);
    assign cv = dut.rob_commit_enable; assign cd = dut.rob_commit_dest;
    assign cval = dut.rob_commit_value; assign ct = dut.rob_commit_tag;
    assign init_ready = 1'b0;
    function automatic int rob_occ(); return dut.rob.count; endfunction
    function automatic int rs_occ(); return dut.rs.busy0 + dut.rs.busy1 + dut.rs.busy2 + dut.rs.busy3; endfunction
    function automatic bit rs_rdy(int e);
        case (e) 0: return dut.rs.busy0 && !dut.rs.qj_valid0 && !dut.rs.qk_valid0;
                 1: return dut.rs.busy1 && !dut.rs.qj_valid1 && !dut.rs.qk_valid1;
                 2: return dut.rs.busy2 && !dut.rs.qj_valid2 && !dut.rs.qk_valid2;
                 default: return dut.rs.busy3 && !dut.rs.qj_valid3 && !dut.rs.qk_valid3; endcase
    endfunction
    function automatic int rs_tag(int e);
        case (e) 0: return dut.rs.rob_tag0; 1: return dut.rs.rob_tag1; 2: return dut.rs.rob_tag2; default: return dut.rs.rob_tag3; endcase
    endfunction
    function automatic bit rob_isfull(); return dut.rob_full; endfunction
    function automatic bit rs_isfull(); return rs_occ() == 4; endfunction
`else
  `ifdef IMPL_V1
    ooo_core_opt dut (.clk, .reset, .instr_valid, .instr_ready, .instr_opcode, .instr_src1, .instr_src2,
                      .instr_dest, .commit_valid(cv), .commit_dest(cd), .commit_value(cval), .commit_tag(ct));
    assign init_ready = 1'b0;
  `else
    ooo_core_v2 #(.AGE_ORDER(`ifdef AGE0 0 `else 1 `endif)) dut (.clk, .reset, .instr_valid, .instr_ready,
        .instr_opcode, .instr_src1, .instr_src2, .instr_dest, .commit_valid(cv), .commit_dest(cd),
        .commit_value(cval), .commit_tag(ct), .init_valid, .init_ready, .init_addr, .init_data);
  `endif
    function automatic int rob_occ(); return (dut.rob.tail - dut.rob.head) & 15; endfunction
    function automatic int rs_occ(); int c; c = 0; for (int k = 0; k < 4; k++) c += dut.rs.busy[k]; return c; endfunction
    function automatic bit rs_rdy(int e); return dut.rs.ready_vec[e]; endfunction
    function automatic int rs_tag(int e); return dut.rs.rob_tag[e]; endfunction
    function automatic bit rob_isfull(); return dut.rob_full; endfunction
    function automatic bit rs_isfull(); return &dut.rs.busy; endfunction
`endif

    // ---------------- program + reference model ----------------
    logic [2:0]  p_op [0:MAXN-1];
    logic [4:0]  p_s1 [0:MAXN-1], p_s2 [0:MAXN-1], p_d [0:MAXN-1];
    logic [31:0] exp_val [0:MAXN-1];
    logic [31:0] arch [0:31];
    int n, ncommit, errors, total_err, base_idx;
    int unsigned rng;
    function automatic int unsigned rnd(); rng = rng * 32'd1664525 + 32'd1013904223; return rng ^ (rng >> 16); endfunction
    function automatic logic [31:0] alu_ref(input logic [2:0] op, input logic [31:0] a, b);
        case (op)
            3'd0: return a + b;  3'd1: return a - b;  3'd2: return a & b;  3'd3: return a | b;
            3'd4: return a ^ b;  3'd5: return a << b; 3'd6: return a >> b;
            default: return (a < b) ? 32'd1 : 32'd0;     // unsigned SLT
        endcase
    endfunction
    task automatic add(input logic [2:0] op, input logic [4:0] s1, s2, d);
        p_op[n] = op; p_s1[n] = s1; p_s2[n] = s2; p_d[n] = d; n++;
    endtask

    // ---------------- monitors (sampled pre-edge at posedge) ----------------
    int cycles, stalls, eu_busy_cyc, rob_occ_sum, rs_occ_sum, alloc_cnt, iss_cnt, started, done, mon_en;
    int tag2idx [0:7]; int iss_pos [0:MAXN-1]; int bypass [0:MAXN-1];
    int inflight [0:31]; int lastprod [0:31];
    int cov_eu_chain, cov_rs_full_iss, cov_rob_full_ret, cov_cdb_alloc, cov_rat_rn_cm, cov_rf_wb_rd, cov_wrap, cov_rs_full, cov_rob_full;
    int inv_err, post_reset_commits, watch_nocommit;

    always @(posedge clk) if (!reset && mon_en) begin
        // --- commit check ---
        if (cv === 1'b1) begin
            if (watch_nocommit) post_reset_commits++;
            if (ncommit >= n) begin $display("ERROR: extra commit (duplicate/stray) tag=%0d R%0d", ct, cd); errors++; end
            else begin
                if (cd !== p_d[ncommit] || cval !== exp_val[ncommit] || ct !== 3'((base_idx + ncommit) % 8)) begin
                    $display("ERROR: commit #%0d got tag=%0d R%0d=%08h exp tag=%0d R%0d=%08h", ncommit, ct, cd, cval,
                             (base_idx + ncommit) % 8, p_d[ncommit], exp_val[ncommit]); errors++;
                end
                if (p_d[ncommit] != 0) inflight[p_d[ncommit]]--;
            end
            ncommit++;
            if (rob_occ() == 0) begin $display("ERROR: commit with empty ROB"); inv_err++; end
        end
        if (started && !done) begin
            cycles++; if (instr_valid && !instr_ready) stalls++;
`ifdef IMPL_BASE
            eu_busy_cyc += dut.execution_busy;
`else
            eu_busy_cyc += dut.execution_busy;
`endif
            rob_occ_sum += rob_occ(); rs_occ_sum += rs_occ();
        end
        if (rob_occ() > 8) begin $display("ERROR: ROB occupancy > 8"); inv_err++; end
        // --- issue event + ready-bypass (starvation) metric ---
        if (dut.rs_issue_enable === 1'b1) begin
            int t, idx; t = dut.rs_issue_rob_tag; idx = tag2idx[t];
            if (idx >= 0 && idx < MAXN) begin
                iss_pos[idx] = iss_cnt;
                for (int e = 0; e < 4; e++)
                    if (rs_rdy(e) && rs_tag(e) != t && tag2idx[rs_tag(e)] < idx) bypass[tag2idx[rs_tag(e)]]++;
            end
            iss_cnt++;
        end
        // --- coverage of simultaneous events ---
        if (rs_isfull()) cov_rs_full++;
        if (rob_isfull()) cov_rob_full++;
        if (dut.rs_issue_enable && dut.rob_allocate_valid && rs_isfull()) cov_rs_full_iss++;
        if (cv && dut.rob_allocate_valid && rob_isfull()) cov_rob_full_ret++;
        if (dut.execution_result_enable && dut.rob_allocate_valid) cov_cdb_alloc++;
        if (cv && dut.rob_allocate_valid && instr_dest != 0 && instr_dest == cd) cov_rat_rn_cm++;
        if (cv && dut.rob_allocate_valid && ((instr_src1 == cd) || (instr_src2 == cd)) && cd != 0) cov_rf_wb_rd++;
`ifndef IMPL_BASE
        if (dut.execution.last_cycle && dut.issue_enable) cov_eu_chain++;
`endif
        // --- allocation bookkeeping (after issue sampling) ---
        if (dut.rob_allocate_valid === 1'b1) begin
            tag2idx[dut.rob_allocate_tag] = alloc_cnt - alloc_base;
            if (instr_dest != 0) begin inflight[instr_dest]++; lastprod[instr_dest] = dut.rob_allocate_tag; end
            if (alloc_cnt >= 8 && alloc_cnt < 8 + 1) cov_wrap++;
            alloc_cnt++;
        end
`ifndef IMPL_BASE
        if (|(dut.rs.issue_sel & ~dut.rs.ready_vec)) begin $display("ERROR: RS issued entry with unresolved operands"); inv_err++; end
        if (dut.issue_enable && !dut.execution_can_accept) begin $display("ERROR: issue while EU cannot accept"); inv_err++; end
`endif
    end
    // idx base for tag2idx: program index = alloc_cnt - alloc_base (set per segment)
    int alloc_base;

    // State invariants at the low phase (post-edge state is stable).
    always @(negedge clk) if (!reset && mon_en) begin
        for (int r = 1; r < 32; r++) begin
            if (dut.rat_unit.mapping_valid[r] !== (inflight[r] > 0)) begin
                $display("ERROR: RAT valid[R%0d]=%b but in-flight writers=%0d", r, dut.rat_unit.mapping_valid[r], inflight[r]); inv_err++;
            end else if (inflight[r] > 0 && dut.rat_unit.mapping_tag[r] !== 3'(lastprod[r])) begin
                $display("ERROR: RAT tag[R%0d]=%0d expected newest producer %0d", r, dut.rat_unit.mapping_tag[r], lastprod[r]); inv_err++;
            end
        end
`ifndef IMPL_BASE
        for (int e = 0; e < 4; e++) begin
            if (dut.rs.busy[e] && dut.rs.qj_valid[e] && !(dut.rob.busy[dut.rs.qj[e]] && !dut.rob.ready[dut.rs.qj[e]])) begin
                $display("ERROR: RS entry %0d waits on stale/completed tag qj=%0d", e, dut.rs.qj[e]); inv_err++; end
            if (dut.rs.busy[e] && dut.rs.qk_valid[e] && !(dut.rob.busy[dut.rs.qk[e]] && !dut.rob.ready[dut.rs.qk[e]])) begin
                $display("ERROR: RS entry %0d waits on stale/completed tag qk=%0d", e, dut.rs.qk[e]); inv_err++; end
        end
`endif
    end

    int skip_reg;     // register excluded from final-RF compare (mid-stream init test)
    function automatic logic [31:0] rf_view(input int r);
`ifdef IMPL_V2
        return dut.rf.written[r] ? dut.rf.registers[r] : 32'd0;     // architectural view
`else
        return dut.rf.registers[r];
`endif
    endfunction

    // ---------------- register loading ----------------
    task automatic init_reg(input logic [4:0] a, input logic [31:0] d);
`ifdef IMPL_V2
        @(negedge clk); init_valid = 1; init_addr = a; init_data = d;
        do @(posedge clk); while (!init_ready);      // fires on this edge
        @(negedge clk); init_valid = 0; init_addr = 0; init_data = 0;
`else
        dut.rf.registers[a] = d;                     // hierarchical preload (baseline / v1)
`endif
    endtask

    task automatic do_reset(input int cyc);
        @(negedge clk); reset = 1; instr_valid = 0; init_valid = 0;
        repeat (cyc) @(posedge clk);
        @(negedge clk); reset = 0;
        base_idx = 0; alloc_cnt = 0; iss_cnt = 0;
        for (int r = 0; r < 32; r++) begin inflight[r] = 0; lastprod[r] = 0; end
    endtask

    function automatic logic [31:0] rand_val(input int r);
        return (r % 3 == 0) ? (rnd() % 40) : rnd();
    endfunction

    // Send the program p_*[0..n-1]; returns when all accepted AND committed.
    task automatic exec_prog(input string name, input bit report);
        int i, to; logic [31:0] ev;
        for (i = 0; i < n; i++) begin
            ev = alu_ref(p_op[i], arch[p_s1[i]], arch[p_s2[i]]);
            exp_val[i] = ev; if (p_d[i] != 0) arch[p_d[i]] = ev;
            iss_pos[i] = -1; bypass[i] = 0;
        end
        ncommit = 0; errors = 0; inv_err = 0; cycles = 0; stalls = 0; eu_busy_cyc = 0; rob_occ_sum = 0; rs_occ_sum = 0;
        started = 0; done = 0; alloc_base = alloc_cnt;
        for (i = 0; i < 8; i++) tag2idx[i] = -1;
        // tag2idx maps ROB tag -> program index of the in-flight instruction
        mon_en = 1;
        for (i = 0; i < n; i++) begin
            @(negedge clk); started = 1;
            instr_valid = 1; instr_opcode = p_op[i]; instr_src1 = p_s1[i]; instr_src2 = p_s2[i]; instr_dest = p_d[i];
            do @(posedge clk); while (!instr_ready);
        end
        @(negedge clk); instr_valid = 0; instr_opcode = 0; instr_src1 = 0; instr_src2 = 0; instr_dest = 0;
        to = 0;
        while (ncommit < n && to < 50 * n + 500) begin @(posedge clk); to++; end
        done = 1; @(negedge clk);
        base_idx = (base_idx + n) % 8;
        if (ncommit != n) begin $display("ERROR: %s lost instructions: %0d/%0d committed", name, ncommit, n); errors++; end
        for (i = 1; i < 32; i++)
            if (i != skip_reg && rf_view(i) !== arch[i]) begin $display("ERROR: %s final R%0d=%08h exp %08h", name, i, rf_view(i), arch[i]); errors++; end
        errors += inv_err;
        if (report) begin
            $display("%s %s: instr=%0d cycles=%0d IPC=%0.3f CPI=%0.3f stalls=%0d", errors ? "FAIL" : "PASS", name, n, cycles,
                     real'(n) / cycles, real'(cycles) / n, stalls);
            $display("BENCH,%s,%s,%0d,%0d,%0d,%0d,%0d,%0d,%0d", IMPL, name, n, cycles, stalls, eu_busy_cyc, rob_occ_sum, rs_occ_sum, max_bypass());
        end
        total_err += errors;
    endtask

    function automatic int max_bypass();
        int m; m = 0; for (int i = 0; i < n; i++) if (bypass[i] > m) m = bypass[i]; return m;
    endfunction

    // Fresh start: reset, load all registers (R1..R31), reference model re-seeded.
    task automatic fresh(input int seed);
        do_reset(2);
        rng = seed; arch[0] = 0;
        for (int r = 1; r < 32; r++) begin arch[r] = rand_val(r); init_reg(r, arch[r]); end
        @(negedge clk);
    endtask

    // ---------------- workload generators ----------------
    task automatic gen_random(input int seed, input int cnt, input int rmax);
        rng = seed * 7919 + 13; n = 0;
        for (int k = 0; k < cnt; k++) add(rnd() % 8, rnd() % rmax, rnd() % rmax, rnd() % rmax);
    endtask

    task automatic prog(input string name, input int seed);
        fresh(seed); exec_prog(name, 1);
    endtask

    // ---------------- ALU boundary workload ----------------
    task automatic alu_boundary();
        logic [31:0] bv [0:11]; int o, a, b;
        bv[0]=0; bv[1]=1; bv[2]=2; bv[3]=31; bv[4]=32; bv[5]=33; bv[6]=32'h7FFFFFFF;
        bv[7]=32'h80000000; bv[8]=32'hFFFFFFFF; bv[9]=32'h80000001; bv[10]=32'h12345678; bv[11]=64;
        do_reset(2); arch[0] = 0;
        for (int r = 1; r <= 12; r++) begin arch[r] = bv[r-1]; init_reg(r, bv[r-1]); end
        for (int r = 13; r < 32; r++) begin arch[r] = 0; init_reg(r, 0); end
        n = 0;
        for (o = 0; o < 8; o++) for (a = 0; a < 12; a++) for (b = 0; b < 12; b++)
            add(o, 1 + a, 1 + b, 13 + ((o * 144 + a * 12 + b) % 19));
        @(negedge clk); exec_prog("alu_boundary", 1);
    endtask

    // ---------------- workload set ----------------
    task automatic bench_set();
        fresh(21); n = 0; for (int k = 0; k < 200; k++) add(k % 8, 1 + k % 5, 6 + k % 5, 11 + k % 20); exec_prog("independent_200", 1);
        fresh(22); n = 0; for (int k = 0; k < 200; k++) add(k % 2, 5, 2, 5); exec_prog("serial_chain_200", 1);
        fresh(23); n = 0; for (int k = 0; k < 200; k++) add(k % 8, (k % 3 == 0) ? 5 : 1 + k % 7, 2 + k % 4, (k % 3 == 0) ? 5 : 8 + k % 20); exec_prog("mixed_dep_200", 1);
        fresh(24); gen_random(24, 1000, 8); exec_prog("random_dense_1000", 1);
        fresh(25); n = 0; for (int k = 0; k < 300; k++) add(k % 8, 1 + k % 6, 7 + k % 6, 13 + k % 18); exec_prog("saturation_300", 1);
        // Starvation adversary: X0 -> {A,B,C,D dependent on X0} -> long ready stream
        fresh(26); n = 0; add(0, 1, 2, 10);
        for (int k = 0; k < 4; k++) add(0, 10, 3 + k, 11 + k);
        for (int k = 0; k < 60; k++) add(k % 8, 1 + k % 5, 20 + k % 4, 20 + k % 10);
        exec_prog("starve_adversary_65", 1);
        alu_boundary();
    endtask

    // ---------------- random regression (10 seeds x 1000) ----------------
    task automatic random_set();
        for (int s = 1; s <= 10; s++) begin
            fresh(100 + s);
            gen_random(s, 1000, (s <= 5) ? 8 : 32);
            exec_prog($sformatf("random_seed%0d_%s", s, (s <= 5) ? "dense8" : "wide32"), 1);
        end
    endtask

    // ---------------- directed hazard tests ----------------
    task automatic directed();
        // RAW chain, WAW, WAR, r0 as src/dest, ROB wrap (> 8 instr)
        fresh(31); n = 0;
        add(0, 1, 2, 3);  add(0, 3, 4, 5);  add(1, 5, 3, 6);          // RAW chain
        add(0, 1, 2, 7);  add(4, 1, 3, 7);  add(2, 7, 7, 7);          // WAW
        add(0, 8, 9, 10); add(0, 1, 1, 8);  add(0, 8, 8, 9);          // WAR (R8 read then rewritten)
        add(0, 1, 2, 0);  add(0, 0, 0, 12); add(1, 0, 1, 13);         // R0 dest / src
        add(5, 4, 4, 14); add(6, 4, 4, 15); add(7, 4, 4, 16);         // shifts / SLT
        exec_prog("directed_hazards", 1);
    endtask

    // ---------------- init-mechanism and reset tests (v2) ----------------
`ifdef IMPL_V2
    task automatic init_tests();
        // 1. From reset with NO init: all registers read zero; R0 hardwired.
        do_reset(2); for (int r = 0; r < 32; r++) arch[r] = 0;
        n = 0; add(0, 1, 2, 3); add(1, 4, 5, 6); add(4, 31, 30, 7); add(0, 0, 0, 8); exec_prog("init_zero_after_reset", 1);
        if (dut.rf.written[31:1] === 31'd0 && dut.rf.written[0] === 1'b0) ;
        // 2. Init through the port, init R0 ignored, values visible to instructions.
        do_reset(2); for (int r = 0; r < 32; r++) arch[r] = 0;
        init_reg(5'd0, 32'hDEADBEEF);                      // ignored
        init_reg(5'd1, 32'h11111111); arch[1] = 32'h11111111;
        init_reg(5'd2, 32'h22222222); arch[2] = 32'h22222222;
        n = 0; add(0, 1, 2, 3); add(0, 0, 1, 4); add(0, 3, 0, 5); exec_prog("init_port_basic", 1);
        // 3. Init asserted while accepted instructions are still in flight: the core drains
        //    (older instructions must use the OLD R1), then writes, then resumes.
        n = 0; for (int k = 0; k < 6; k++) add(0, 1, 2, 10 + k);      // read R1 (old value 0x11111111)
        skip_reg = 1;
        fork
            begin : fk_exec exec_prog("init_mid_stream_pre", 1); end
            begin : fk_init
                wait (alloc_cnt - alloc_base >= 6 && started);
                @(posedge clk); init_reg(5'd1, 32'hCAFEF00D);
            end
        join
        skip_reg = -1;
        arch[1] = 32'hCAFEF00D;
        n = 0; add(0, 1, 2, 20); add(0, 1, 1, 21); exec_prog("init_mid_stream_post", 1);
        if (init_ready !== 1'b1) begin $display("ERROR: init_ready not high when idle"); total_err++; end
    endtask

    // reset scenarios: kind 0 idle, 1 active EU, 2 full RS, 3 full ROB, 4 pending deps
    task automatic reset_scenario(input int kind, input string name);
        int k, guard; bit hit; int pre_err;
        pre_err = total_err;
        fresh(40 + kind);
        mon_en = 0;
        n = 0; hit = 0; guard = 0;
        case (kind)
            0: begin for (k = 0; k < 3; k++) begin add(0, 1, 2, 3 + k); end n = 3; end
            default: ;
        endcase
        // feed instructions without the commit checker; stop when the target condition appears
        k = 0;
        while (!hit && guard < 3000) begin
            @(negedge clk);
            instr_valid = (kind != 0 || k < 3);
            instr_opcode = k % 8; instr_src1 = (kind == 2 || kind == 4 || (kind == 3 && k % 2 == 0)) ? 5'd5 : 1 + k % 6;
            instr_src2 = 2 + k % 4; instr_dest = (kind == 2 || kind == 4 || (kind == 3 && k % 2 == 0)) ? 5'd5 : 8 + k % 20;
            if (kind == 3) begin instr_opcode = rnd() % 8; instr_src1 = rnd() % 8; instr_src2 = rnd() % 8; instr_dest = rnd() % 8; end
            @(posedge clk); if (instr_valid && instr_ready) k++;
            guard++;
            case (kind)
                0: hit = (k >= 3) && guard > 40 && (dut.rob.empty);
                1: hit = dut.execution_busy;
                2: hit = rs_isfull();
                3: hit = rob_isfull();
                4: hit = (|dut.rs.qj_valid) || (|dut.rs.qk_valid);
            endcase
        end
        if (!hit) begin $display("ERROR: reset scenario %s: target state never reached", name); total_err++; end
        // reset while state is live; also present a valid instruction DURING reset
        @(negedge clk); reset = 1; instr_valid = 1; instr_opcode = 0; instr_src1 = 1; instr_src2 = 2; instr_dest = 9;
        @(posedge clk);
        if (instr_ready !== 1'b0) begin $display("ERROR: %s: instr_ready high during reset", name); total_err++; end
        @(negedge clk); instr_valid = 0; @(posedge clk); @(negedge clk); reset = 0;
        post_reset_commits = 0; watch_nocommit = 1; mon_en = 1;
        for (k = 0; k < 30; k++) begin
            @(posedge clk);
            if (cv === 1'b1 || dut.execution_result_enable === 1'b1) begin $display("ERROR: %s: pre-reset activity after reset", name); total_err++; end
        end
        watch_nocommit = 0; mon_en = 0;
        if (!(dut.rob.empty === 1'b1 && dut.rs.busy === 4'd0 && dut.rat_unit.mapping_valid === 32'd0 &&
              dut.execution.busy === 1'b0 && dut.rf.written === 32'd0)) begin
            $display("ERROR: %s: state not cleared by reset", name); total_err++;
        end
        // Recovery: registers read 0 after reset (defined), then init + random program
        base_idx = 0; alloc_cnt = 0; for (int r = 0; r < 32; r++) begin inflight[r] = 0; lastprod[r] = 0; arch[r] = 0; end
        n = 0; add(0, 1, 2, 3); add(1, 3, 4, 5); add(0, 9, 9, 10);
        exec_prog($sformatf("%s_zero_state", name), 0);
        fresh(60 + kind); gen_random(60 + kind, 300, 8); exec_prog($sformatf("%s_recovery", name), 0);
        $display("%s reset_%s (target state hit=%0d)", (total_err == pre_err) ? "PASS" : "FAIL", name, hit);
    endtask
`endif

    // ---------------- main ----------------
    initial begin
        total_err = 0; skip_reg = -1; mon_en = 0; started = 0; done = 0; watch_nocommit = 0; alloc_base = 0;
        for (int i = 0; i < MAXN; i++) begin iss_pos[i] = -1; bypass[i] = 0; end
        for (int i = 0; i < 8; i++) tag2idx[i] = -1;
        $display("IMPL=%s", IMPL);
        directed();
        random_set();
        bench_set();
`ifdef IMPL_V2
        init_tests();
        reset_scenario(0, "reset_idle");
        reset_scenario(1, "reset_exec");
        reset_scenario(2, "reset_rs_full");
        reset_scenario(3, "reset_rob_full");
        reset_scenario(4, "reset_pending_deps");
`endif
        $display("COVERAGE,%s,rs_full_cycles=%0d,rob_full_cycles=%0d,rs_full_issue_alloc=%0d,rob_full_retire_alloc=%0d,eu_complete_accept=%0d,cdb_and_alloc=%0d,rat_rename_commit_same_reg=%0d,commit_and_operand_read=%0d",
                 IMPL, cov_rs_full, cov_rob_full, cov_rs_full_iss, cov_rob_full_ret, cov_eu_chain, cov_cdb_alloc, cov_rat_rn_cm, cov_rf_wb_rd);
        if (total_err == 0) $display("TB_RESULT: PASS"); else $display("TB_RESULT: FAIL errors=%0d", total_err);
        $finish;
    end
    initial begin #400_000_000; $display("ERROR: global TIMEOUT"); $display("TB_RESULT: FAIL timeout"); $finish; end
endmodule
