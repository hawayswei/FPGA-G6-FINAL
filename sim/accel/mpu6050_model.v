// -----------------------------------------------------------------------------
// Module : mpu6050_model
// Owner  : integrator (simulation only)
// Purpose: Behavioral I2C slave model of an MPU-6050 (copy of
//          hw_tests/gy521_mpu6050/sim/mpu6050_model.v) for tb_acl_gy521.
//          - 7-bit address ADDR; ACKs only when enable = 1.
//          - Write: first data byte = register pointer, following bytes are
//            written with auto-increment.
//          - Read: returns registers from the pointer with auto-increment,
//            stops sending after a master NACK.
//          - Reset values: WHO_AM_I (0x75) = WHO, PWR_MGMT_1 (0x6B) = 0x40
//            (sleep). While asleep the sensor data registers 0x3B..0x48
//            read as 0, so the testbench sees whether the wake-up write worked.
//          - Counts STARTs (including repeated STARTs), STOPs and bytes.
// Clock  : none (event driven on SCL/SDA)
// Reset  : none
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module mpu6050_model #(
    parameter [6:0] ADDR = 7'h68,
    parameter [7:0] WHO  = 8'h68
) (
    inout wire scl_io,
    inout wire sda_io
);
    reg sda_low = 1'b0;
    assign sda_io = sda_low ? 1'b0 : 1'bz;

    reg        enable   = 1'b1;
    reg  [7:0] regs [0:127];
    reg  [6:0] ptr      = 7'd0;
    integer    starts   = 0;
    integer    stops    = 0;
    integer    wr_bytes = 0;
    integer    rd_bytes = 0;
    integer    i;
    integer    k;
    reg  [7:0] sh;
    reg        rw;
    reg        first;
    reg        go;

    initial begin
        for (i = 0; i < 128; i = i + 1) regs[i] = 8'h00;
        regs[7'h75] = WHO;
        regs[7'h6B] = 8'h40;
    end

    function [7:0] rdreg;
        input [6:0] a;
        begin
            if (regs[7'h6B][6] && a >= 7'h3B && a <= 7'h48)
                rdreg = 8'h00;
            else
                rdreg = regs[a];
        end
    endfunction

    task set_accel;
        input [15:0] x;
        input [15:0] y;
        input [15:0] z;
        begin
            regs[7'h3B] = x[15:8]; regs[7'h3C] = x[7:0];
            regs[7'h3D] = y[15:8]; regs[7'h3E] = y[7:0];
            regs[7'h3F] = z[15:8]; regs[7'h40] = z[7:0];
        end
    endtask

    reg start_pend = 1'b0;   // level flag: an event could be missed

    // START / repeated START: SDA falls while SCL is high
    always @(negedge sda_io) begin
        if (scl_io === 1'b1) begin
            starts = starts + 1;
            disable xfer;
            sda_low = 1'b0;
            start_pend = 1'b1;
        end
    end

    // STOP: SDA rises while SCL is high
    always @(posedge sda_io) begin
        if (scl_io === 1'b1) begin
            stops = stops + 1;
            disable xfer;
            sda_low = 1'b0;
        end
    end

    always begin
        wait (start_pend);
        start_pend = 1'b0;
        begin : xfer
            sh = 8'h00;
            for (k = 0; k < 8; k = k + 1) begin
                @(posedge scl_io);
                sh = {sh[6:0], sda_io};
            end
            if (enable && sh[7:1] == ADDR) begin
                rw = sh[0];
                @(negedge scl_io);
                sda_low = 1'b1;                     // address ACK
                @(negedge scl_io);
                sda_low = 1'b0;
                if (!rw) begin
                    first = 1'b1;
                    forever begin
                        for (k = 0; k < 8; k = k + 1) begin
                            @(posedge scl_io);
                            sh = {sh[6:0], sda_io};
                        end
                        @(negedge scl_io);
                        sda_low = 1'b1;             // data ACK
                        if (first) begin
                            ptr = sh[6:0];
                        end else begin
                            regs[ptr] = sh;
                            ptr = ptr + 7'd1;
                            wr_bytes = wr_bytes + 1;
                        end
                        first = 1'b0;
                        @(negedge scl_io);
                        sda_low = 1'b0;
                    end
                end else begin
                    go = 1'b1;
                    while (go) begin
                        sh = rdreg(ptr);
                        ptr = ptr + 7'd1;
                        rd_bytes = rd_bytes + 1;
                        for (k = 0; k < 8; k = k + 1) begin
                            sda_low = ~sh[7];
                            sh = {sh[6:0], 1'b0};
                            @(negedge scl_io);
                        end
                        sda_low = 1'b0;             // release for master ACK
                        @(posedge scl_io);
                        go = (sda_io === 1'b0);
                        @(negedge scl_io);
                    end
                end
            end
        end
    end
endmodule
