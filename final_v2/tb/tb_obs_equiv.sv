`timescale 1ns/1ps
// Lock-step equivalence: original ooo_core vs ooo_core_obs (observability copy used for
// fair synthesis). Compares instr_ready every cycle and commit_* of the original's ROB
// against the obs ports. 20000 cycles of reproducible random traffic incl. resets.
module tb_obs_equiv;
    logic clk = 0, reset = 1, v = 0; logic [2:0] op = 0; logic [4:0] s1 = 0, s2 = 0, d = 0;
    logic r_a, r_b, cv; logic [4:0] cd; logic [31:0] cval; logic [2:0] ct;
    int unsigned rng = 32'hC0FFEE; int errs = 0, commits = 0;
    always #5 clk = ~clk;
    ooo_core     a (.clk, .reset, .instr_valid(v), .instr_ready(r_a), .instr_opcode(op), .instr_src1(s1), .instr_src2(s2), .instr_dest(d));
    ooo_core_obs b (.clk, .reset, .instr_valid(v), .instr_ready(r_b), .instr_opcode(op), .instr_src1(s1), .instr_src2(s2), .instr_dest(d),
                    .commit_valid(cv), .commit_dest(cd), .commit_value(cval), .commit_tag(ct));
    function automatic int unsigned rnd(); rng = rng * 32'd1664525 + 32'd1013904223; return rng ^ (rng >> 16); endfunction
    initial begin
        for (int r = 1; r < 32; r++) begin a.rf.registers[r] = rnd(); b.rf.registers[r] = a.rf.registers[r]; end
        repeat (2) @(posedge clk); @(negedge clk); reset = 0;
        for (int c = 0; c < 20000; c++) begin
            @(negedge clk);
            v = (rnd() % 4) != 0; op = rnd() % 8; s1 = rnd() % 8; s2 = rnd() % 8; d = rnd() % 8;
            reset = (c % 5000 == 4999);
            #1;
            if (r_a !== r_b) begin errs++; if (errs < 5) $display("ERROR: instr_ready differs at cycle %0d", c); end
            if (cv !== a.rob_commit_enable || (cv && (cd !== a.rob_commit_dest || cval !== a.rob_commit_value || ct !== a.rob_commit_tag))) begin
                errs++; if (errs < 5) $display("ERROR: commit differs at cycle %0d", c); end
            if (cv) commits++;
        end
        if (errs == 0 && commits > 1000) $display("PASS: obs copy lock-step equal to original (%0d commits compared)", commits);
        else $display("ERROR: errs=%0d commits=%0d", errs, commits);
        $display("TB_RESULT: %s", (errs == 0 && commits > 1000) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
