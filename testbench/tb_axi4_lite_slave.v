//==============================================================================
// tb_axi4_lite_slave.v
// Testbench that acts as an AXI4-Lite MASTER using two tasks:
//   axi_write(addr, data, strobe)   and   axi_read(addr)
// It checks the results itself and prints PASS / FAIL.
//==============================================================================
`timescale 1ns/1ps

module tb_axi4_lite_slave;

    reg         ACLK = 0;
    reg         ARESETN = 0;

    reg  [31:0] AWADDR;  reg AWVALID;  wire AWREADY;
    reg  [31:0] WDATA;   reg [3:0] WSTRB; reg WVALID; wire WREADY;
    wire [1:0]  BRESP;   wire BVALID;  reg BREADY;
    reg  [31:0] ARADDR;  reg ARVALID;  wire ARREADY;
    wire [31:0] RDATA;   wire [1:0] RRESP; wire RVALID; reg RREADY;

    axi4_lite_slave dut (
        .ACLK(ACLK), .ARESETN(ARESETN),
        .AWADDR(AWADDR), .AWVALID(AWVALID), .AWREADY(AWREADY),
        .WDATA(WDATA), .WSTRB(WSTRB), .WVALID(WVALID), .WREADY(WREADY),
        .BRESP(BRESP), .BVALID(BVALID), .BREADY(BREADY),
        .ARADDR(ARADDR), .ARVALID(ARVALID), .ARREADY(ARREADY),
        .RDATA(RDATA), .RRESP(RRESP), .RVALID(RVALID), .RREADY(RREADY)
    );

    always #5 ACLK = ~ACLK;                 // 100 MHz clock

    reg [31:0] rd_data;                     // results of the last read/write
    reg [1:0]  rd_resp, wr_resp;
    integer    errors = 0;

    // ---------------- master write transaction ----------------
    task axi_write(input [31:0] addr, input [31:0] data, input [3:0] strb);
    begin
        @(posedge ACLK); #1;
        AWADDR = addr; AWVALID = 1;         // offer address
        WDATA  = data; WSTRB = strb; WVALID = 1;   // offer data
        BREADY = 1;                         // ready for the response

        @(posedge ACLK);
        while (!(AWREADY && WREADY)) @(posedge ACLK);   // wait for handshake
        #1; AWVALID = 0; WVALID = 0;        // done offering

        @(posedge ACLK);
        while (!BVALID) @(posedge ACLK);    // wait for write response
        wr_resp = BRESP;
        #1; BREADY = 0;
    end
    endtask

    // ---------------- master read transaction ----------------
    task axi_read(input [31:0] addr);
    begin
        @(posedge ACLK); #1;
        ARADDR = addr; ARVALID = 1;         // offer address
        RREADY = 1;                         // ready for the data

        @(posedge ACLK);
        while (!ARREADY) @(posedge ACLK);   // wait for address handshake
        #1; ARVALID = 0;

        @(posedge ACLK);
        while (!RVALID) @(posedge ACLK);    // wait for read data
        rd_data = RDATA; rd_resp = RRESP;
        #1; RREADY = 0;
    end
    endtask

    // ---------------- checker ----------------
    task check(input [31:0] got, input [31:0] exp, input [1:0] resp,
               input [1:0] exp_resp, input [255:0] name);
    begin
        if (got !== exp || resp !== exp_resp) begin
            $display("FAIL  %0s: data=%h (exp %h) resp=%b (exp %b)",
                      name, got, exp, resp, exp_resp);
            errors = errors + 1;
        end else
            $display("PASS  %0s: data=%h resp=%b", name, got, resp);
    end
    endtask

    initial begin
        $dumpfile("axi.vcd"); $dumpvars(0, tb_axi4_lite_slave);
        AWVALID = 0; WVALID = 0; BREADY = 0; ARVALID = 0; RREADY = 0;
        AWADDR = 0; WDATA = 0; WSTRB = 0; ARADDR = 0;

        repeat (3) @(posedge ACLK);
        ARESETN = 1;                        // release reset

        // 1. Write all four registers, read them back
        axi_write(32'h00, 32'hDEADBEEF, 4'hF); check(wr_resp, 0, wr_resp, 2'b00, "write reg0 resp");
        axi_write(32'h04, 32'h11111111, 4'hF);
        axi_write(32'h08, 32'h22222222, 4'hF);
        axi_write(32'h0C, 32'h33333333, 4'hF);

        axi_read(32'h00); check(rd_data, 32'hDEADBEEF, rd_resp, 2'b00, "read reg0");
        axi_read(32'h04); check(rd_data, 32'h11111111, rd_resp, 2'b00, "read reg1");
        axi_read(32'h08); check(rd_data, 32'h22222222, rd_resp, 2'b00, "read reg2");
        axi_read(32'h0C); check(rd_data, 32'h33333333, rd_resp, 2'b00, "read reg3");

        // 2. Byte strobes: only update the lowest and highest byte of reg0
        axi_write(32'h00, 32'hAABBCCDD, 4'b1001);
        axi_read (32'h00); check(rd_data, 32'hAAADBEDD, rd_resp, 2'b00, "wstrb 1001");
        // (bytes 0 and 3 replaced: DE AD BE EF -> AA AD BE DD)

        // 3. Out-of-range address -> SLVERR, register file unchanged
        axi_write(32'h40, 32'hFFFFFFFF, 4'hF);
        if (wr_resp !== 2'b10) begin $display("FAIL  bad write resp=%b", wr_resp); errors = errors + 1; end
        else $display("PASS  bad write address -> SLVERR");
        axi_read(32'h40);  check(rd_data, 32'h0, rd_resp, 2'b10, "read bad address");

        if (errors == 0) $display("\nALL TESTS PASSED");
        else             $display("\n%0d TEST(S) FAILED", errors);
        $finish;
    end

    // safety timeout
    initial begin #20000; $display("TIMEOUT"); $finish; end
endmodule
