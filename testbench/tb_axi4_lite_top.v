//==============================================================================
// tb_axi4_lite_top.v
// System-level test: user commands -> master -> AXI bus -> slave.
//==============================================================================
`timescale 1ns/1ps

module tb_axi4_lite_top;

    reg         ACLK = 0;
    reg         ARESETN = 0;
    reg         wr_start = 0, rd_start = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [3:0]  wstrb = 0;
    wire        busy, done;
    wire [31:0] rdata;
    wire [1:0]  resp;

    axi4_lite_top dut (
        .ACLK(ACLK), .ARESETN(ARESETN),
        .wr_start(wr_start), .rd_start(rd_start),
        .addr(addr), .wdata(wdata), .wstrb(wstrb),
        .busy(busy), .done(done), .rdata(rdata), .resp(resp)
    );

    always #5 ACLK = ~ACLK;

    integer errors = 0;
    reg [31:0] got_data;
    reg [1:0]  got_resp;

    // Ask the master to do a write, wait until it is finished
    task do_write(input [31:0] a, input [31:0] d, input [3:0] s);
    begin
        @(posedge ACLK); #1;
        addr = a; wdata = d; wstrb = s; wr_start = 1;
        @(posedge ACLK); #1;
        wr_start = 0;
        wait (done);
        got_resp = resp;
    end
    endtask

    // Ask the master to do a read, wait until it is finished
    task do_read(input [31:0] a);
    begin
        @(posedge ACLK); #1;
        addr = a; rd_start = 1;
        @(posedge ACLK); #1;
        rd_start = 0;
        wait (done);
        got_data = rdata; got_resp = resp;
    end
    endtask

    task expect_read(input [31:0] a, input [31:0] exp_d, input [1:0] exp_r);
    begin
        do_read(a);
        if (got_data !== exp_d || got_resp !== exp_r) begin
            $display("FAIL  read  @%h: got %h/%b, expected %h/%b",
                      a, got_data, got_resp, exp_d, exp_r);
            errors = errors + 1;
        end else
            $display("PASS  read  @%h = %h (resp %b)", a, got_data, got_resp);
    end
    endtask

    task expect_write(input [31:0] a, input [31:0] d, input [3:0] s, input [1:0] exp_r);
    begin
        do_write(a, d, s);
        if (got_resp !== exp_r) begin
            $display("FAIL  write @%h: resp %b, expected %b", a, got_resp, exp_r);
            errors = errors + 1;
        end else
            $display("PASS  write @%h <= %h strb=%b (resp %b)", a, d, s, got_resp);
    end
    endtask

    integer k;

    initial begin
        $dumpfile("axi_top.vcd"); $dumpvars(0, tb_axi4_lite_top);
        repeat (3) @(posedge ACLK);
        ARESETN = 1;

        // 1. registers start at zero after reset
        expect_read (32'h00, 32'h0, 2'b00);

        // 2. write / read back every register
        expect_write(32'h00, 32'hDEADBEEF, 4'hF, 2'b00);
        expect_write(32'h04, 32'hCAFEBABE, 4'hF, 2'b00);
        expect_write(32'h08, 32'h12345678, 4'hF, 2'b00);
        expect_write(32'h0C, 32'hA5A5A5A5, 4'hF, 2'b00);
        expect_read (32'h00, 32'hDEADBEEF, 2'b00);
        expect_read (32'h04, 32'hCAFEBABE, 2'b00);
        expect_read (32'h08, 32'h12345678, 2'b00);
        expect_read (32'h0C, 32'hA5A5A5A5, 2'b00);

        // 3. byte strobes
        expect_write(32'h00, 32'h000000FF, 4'b0001, 2'b00);   // lowest byte only
        expect_read (32'h00, 32'hDEADBEFF, 2'b00);
        expect_write(32'h04, 32'hAB000000, 4'b1000, 2'b00);   // highest byte only
        expect_read (32'h04, 32'hABFEBABE, 2'b00);

        // 4. out-of-range address -> SLVERR, nothing changes
        expect_write(32'h10, 32'hFFFFFFFF, 4'hF, 2'b10);
        expect_read (32'h10, 32'h0,        2'b10);
        expect_read (32'h08, 32'h12345678, 2'b00);

        // 5. many back-to-back transactions
        for (k = 0; k < 4; k = k + 1) begin
            expect_write(k*4, 32'h1000_0000 + k, 4'hF, 2'b00);
            expect_read (k*4, 32'h1000_0000 + k, 2'b00);
        end

        if (errors == 0) $display("\nALL TESTS PASSED");
        else             $display("\n%0d TEST(S) FAILED", errors);
        $finish;
    end

    initial begin #100000; $display("TIMEOUT"); $finish; end
endmodule
