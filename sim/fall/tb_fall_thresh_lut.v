// ============================================================================
// Testbench : tb_fall_thresh_lut
// DUT       : fall_thresh_lut
// Checks    : for every mode 0..3 and every height 0..255 cm, all outputs
//             match the spreadsheet docs/fall/ArmGuardian_Fall_Detection_LUT.xlsx
//             (values typed in again here in 0.01 g and samples), and every
//             squared threshold equals round(g * 256)^2 computed from the
//             0.01 g value (1 g = 256 LSB). Also checks the reset values
//             (adult, 170 cm). Mode encoding: 0 adult, 1 elderly, 2 sport.
// Run time  : about 8.3 us of simulated time ("run 10us"; never "run all" in
//             the Vivado MCP/Tcl console).
// Expected  : prints "TB PASS".
// ============================================================================
`timescale 1ns / 1ps

module tb_fall_thresh_lut;

    reg        clk_i   = 1'b0;
    reg        rst_n_i = 1'b0;
    reg  [1:0] mode_i   = 2'd0;
    reg  [7:0] height_i = 8'd0;
    wire [23:0] lft_sq_o, uft_sq_o;
    wire [7:0]  ff_min_o, window_o;
    wire [8:0]  lft_cg_o, uft_cg_o;
    wire [2:0]  band_o;

    fall_thresh_lut dut (
        .clk_i    (clk_i),
        .rst_n_i  (rst_n_i),
        .mode_i   (mode_i),
        .height_i (height_i),
        .lft_sq_o (lft_sq_o),
        .uft_sq_o (uft_sq_o),
        .ff_min_o (ff_min_o),
        .window_o (window_o),
        .lft_cg_o (lft_cg_o),
        .uft_cg_o (uft_cg_o),
        .band_o   (band_o)
    );

    always #4 clk_i = ~clk_i;   // 125 MHz

    integer errors = 0, checks = 0;
    integer m, h, b, mm, col;
    integer exp_lft_cg, exp_uft_cg, exp_ff, exp_win, exp_lft_sq, exp_uft_sq;

    // spreadsheet, typed in again. Rows: band 0..4, columns: elderly, adult, sport
    function integer uft_cg_tab(input integer band, input integer mode);
        begin
            case (band * 3 + mode)
                0: uft_cg_tab = 220;  1: uft_cg_tab = 180;  2: uft_cg_tab = 320;
                3: uft_cg_tab = 230;  4: uft_cg_tab = 180;  5: uft_cg_tab = 335;
                6: uft_cg_tab = 240;  7: uft_cg_tab = 180;  8: uft_cg_tab = 350;
                9: uft_cg_tab = 250; 10: uft_cg_tab = 180; 11: uft_cg_tab = 365;
               12: uft_cg_tab = 260; 13: uft_cg_tab = 180; 14: uft_cg_tab = 380;
               default: uft_cg_tab = -1;
            endcase
        end
    endfunction

    function integer ff_tab(input integer band, input integer mode);
        begin
            case (band * 3 + mode)
                0: ff_tab = 5;   1: ff_tab = 7;   2: ff_tab = 9;
                3: ff_tab = 6;   4: ff_tab = 8;   5: ff_tab = 10;
                6: ff_tab = 6;   7: ff_tab = 8;   8: ff_tab = 10;
                9: ff_tab = 7;  10: ff_tab = 9;  11: ff_tab = 11;
               12: ff_tab = 8;  13: ff_tab = 10; 14: ff_tab = 12;
               default: ff_tab = -1;
            endcase
        end
    endfunction

    // round(cg * 256 / 100)^2, half rounds up (1 g = 256 LSB, acl_gy521)
    function integer cg_to_sq(input integer cg);
        integer lsb;
        begin
            lsb = (cg * 256 + 50) / 100;
            cg_to_sq = lsb * lsb;
        end
    endfunction

    task check(input [255:0] what, input integer got, input integer expected);
        begin
            checks = checks + 1;
            if (got !== expected) begin
                errors = errors + 1;
                if (errors <= 20)
                    $display("ERROR mode=%0d height=%0d %0s: got %0d, expected %0d",
                             mode_i, height_i, what, got, expected);
            end
        end
    endtask

    initial begin
        // ---- reset values -------------------------------------------------
        repeat (3) @(posedge clk_i);
        #1;
        check("reset lft_sq", lft_sq_o, 32041);
        check("reset uft_sq", uft_sq_o, 212521);
        check("reset ff_min", ff_min_o, 5);
        check("reset window", window_o, 53);
        check("reset band",   band_o,   3);
        rst_n_i = 1'b1;

        // ---- full sweep -----------------------------------------------------
        for (m = 0; m < 4; m = m + 1) begin
            for (h = 0; h < 256; h = h + 1) begin
                mode_i   = m;
                height_i = h;
                @(posedge clk_i); #1;           // outputs registered: 1 cycle

                b  = (h < 150) ? 0 : (h < 160) ? 1 : (h < 170) ? 2 : (h < 180) ? 3 : 4;
                mm  = (m == 3) ? 0 : m;         // 2'b11 behaves as adult
                col = (mm == 0) ? 1 : (mm == 1) ? 0 : 2;   // mode -> spreadsheet column
                exp_lft_cg = (col == 0) ? 70 : (col == 1) ? 70 : 50;   // adult 60 -> 70 (2026-12-09)
                exp_uft_cg = uft_cg_tab(b, col);
                exp_ff     = (col == 1) ? 5 : ff_tab(b, col);         // adult 5 in all bands (2026-12-09)
                exp_win    = (b == 0) ? 45 : (b == 1) ? 48 : (b == 2) ? 50 : (b == 3) ? 53 : 56;
                exp_lft_sq = cg_to_sq(exp_lft_cg);
                exp_uft_sq = cg_to_sq(exp_uft_cg);

                check("band",   band_o,   b);
                check("lft_cg", lft_cg_o, exp_lft_cg);
                check("uft_cg", uft_cg_o, exp_uft_cg);
                check("lft_sq", lft_sq_o, exp_lft_sq);
                check("uft_sq", uft_sq_o, exp_uft_sq);
                check("ff_min", ff_min_o, exp_ff);
                check("window", window_o, exp_win);
            end
        end

        $display("tb_fall_thresh_lut: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("TB PASS");
        else             $display("TB FAIL");
        $finish;
    end

endmodule
