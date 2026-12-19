//==============================================================================
// tb_axi4_lite_master.v
// Unit test for the MASTER alone.
//
// The real slave is NOT used here. Instead this testbench contains a small,
// configurable behavioural slave model so we can force situations the real
// slave never produces:
//   * AWREADY and WREADY arriving on different cycles (either one first)
//   * slow write responses and slow read data
//   * error responses (SLVERR)
// A protocol checker also watches the master's outputs on every clock.
//==============================================================================
`timescale 1ns/1ps

module tb_axi4_lite_master;

    reg         ACLK = 0;
    reg         ARESETN = 0;

    // user side
    reg         wr_start = 0, rd_start = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [3:0]  wstrb = 0;
    wire        busy, done;
    wire [31:0] rdata;
    wire [1:0]  resp;

    // AXI bus: master outputs (wire) / slave-model outputs (reg)
    wire [31:0] AWADDR, WDATA, ARADDR;
    wire [3:0]  WSTRB;
    wire        AWVALID, WVALID, BREADY, ARVALID, RREADY;
    reg         AWREADY = 0, WREADY = 0, BVALID = 0, ARREADY = 0, RVALID = 0;
    reg  [1:0]  BRESP = 0, RRESP = 0;
    reg  [31:0] RDATA = 0;

    axi4_lite_master dut (
        .ACLK(ACLK), .ARESETN(ARESETN),
        .wr_start(wr_start), .rd_start(rd_start),
        .addr(addr), .wdata(wdata), .wstrb(wstrb),
        .busy(busy), .done(done), .rdata(rdata), .resp(resp),
        .AWADDR(AWADDR), .AWVALID(AWVALID), .AWREADY(AWREADY),
        .WDATA(WDATA), .WSTRB(WSTRB), .WVALID(WVALID), .WREADY(WREADY),
        .BRESP(BRESP), .BVALID(BVALID), .BREADY(BREADY),
        .ARADDR(ARADDR), .ARVALID(ARVALID), .ARREADY(ARREADY),
        .RDATA(RDATA), .RRESP(RRESP), .RVALID(RVALID), .RREADY(RREADY)
    );

    always #5 ACLK = ~ACLK;

    integer errors = 0;

    task fail(input [511:0] msg);
    begin
        $display("FAIL  %0s  (t=%0t)", msg, $time);
        errors = errors + 1;
    end
    endtask

    //--------------------------------------------------------------------------
    // Behavioural slave model. Delays are in clock cycles and can be changed
    // from the tests below.
    //--------------------------------------------------------------------------
    integer aw_delay = 0, w_delay = 0, b_delay = 0, ar_delay = 0, r_delay = 0;
    reg [1:0]  b_resp_cfg = 2'b00, r_resp_cfg = 2'b00;
    reg [31:0] r_data_cfg = 32'h0;

    // what the model captured from the master
    reg [31:0] cap_awaddr, cap_wdata, cap_araddr;
    reg [3:0]  cap_wstrb;
    reg        aw_got = 0, w_got = 0, ar_got = 0;
    integer    aw_count = 0, ar_count = 0;

    // --- AW channel ---
    always begin
        @(posedge ACLK);
        while (AWVALID !== 1'b1) @(posedge ACLK);
        repeat (aw_delay) @(posedge ACLK);
        #1 AWREADY = 1;
        @(posedge ACLK);                       // handshake edge
        if (!AWVALID) fail("AWVALID dropped before handshake");
        cap_awaddr = AWADDR; aw_got = 1; aw_count = aw_count + 1;
        #1 AWREADY = 0;
    end

    // --- W channel ---
    always begin
        @(posedge ACLK);
        while (WVALID !== 1'b1) @(posedge ACLK);
        repeat (w_delay) @(posedge ACLK);
        #1 WREADY = 1;
        @(posedge ACLK);
        if (!WVALID) fail("WVALID dropped before handshake");
        cap_wdata = WDATA; cap_wstrb = WSTRB; w_got = 1;
        #1 WREADY = 0;
    end

    // --- B channel: respond once both AW and W have been received ---
    always begin
        wait (aw_got && w_got);
        aw_got = 0; w_got = 0;
        repeat (b_delay) @(posedge ACLK);
        #1 BVALID = 1; BRESP = b_resp_cfg;
        @(posedge ACLK);
        while (!BREADY) @(posedge ACLK);       // wait for B handshake
        #1 BVALID = 0; BRESP = 0;
    end

    // --- AR channel ---
    always begin
        @(posedge ACLK);
        while (ARVALID !== 1'b1) @(posedge ACLK);
        repeat (ar_delay) @(posedge ACLK);
        #1 ARREADY = 1;
        @(posedge ACLK);
        if (!ARVALID) fail("ARVALID dropped before handshake");
        cap_araddr = ARADDR; ar_got = 1; ar_count = ar_count + 1;
        #1 ARREADY = 0;
    end

    // --- R channel ---
    always begin
        wait (ar_got);
        ar_got = 0;
        repeat (r_delay) @(posedge ACLK);
        #1 RVALID = 1; RDATA = r_data_cfg; RRESP = r_resp_cfg;
        @(posedge ACLK);
        while (!RREADY) @(posedge ACLK);       // wait for R handshake
        #1 RVALID = 0; RDATA = 0; RRESP = 0;
    end

    //--------------------------------------------------------------------------
    // Protocol checker: once VALID is raised it must stay high, with a stable
    // payload, until READY has been seen. Also: done must be a 1-cycle pulse.
    //--------------------------------------------------------------------------
    reg        p_awv = 0, p_awr = 0, p_wv = 0, p_wr = 0, p_arv = 0, p_arr = 0;
    reg [31:0] p_awaddr, p_wdata, p_araddr;
    reg [3:0]  p_wstrb;
    reg        p_done = 0;

    always @(posedge ACLK) begin
        if (ARESETN) begin
            if (p_awv && !p_awr && !(AWVALID && AWADDR == p_awaddr))
                fail("AW changed/dropped while waiting for AWREADY");
            if (p_wv && !p_wr && !(WVALID && WDATA == p_wdata && WSTRB == p_wstrb))
                fail("W changed/dropped while waiting for WREADY");
            if (p_arv && !p_arr && !(ARVALID && ARADDR == p_araddr))
                fail("AR changed/dropped while waiting for ARREADY");
            if (p_done && done)
                fail("done was high for more than one cycle");
        end
        p_awv <= AWVALID; p_awr <= AWREADY; p_awaddr <= AWADDR;
        p_wv  <= WVALID;  p_wr  <= WREADY;  p_wdata  <= WDATA; p_wstrb <= WSTRB;
        p_arv <= ARVALID; p_arr <= ARREADY; p_araddr <= ARADDR;
        p_done <= done;
    end

    //--------------------------------------------------------------------------
    // User-side helper tasks
    //--------------------------------------------------------------------------
    reg [31:0] got_rdata;
    reg [1:0]  got_resp;

    task start_write(input [31:0] a, input [31:0] d, input [3:0] s);
    begin
        @(posedge ACLK); #1;
        addr = a; wdata = d; wstrb = s; wr_start = 1;
        @(posedge ACLK); #1;
        wr_start = 0;
    end
    endtask

    task start_read(input [31:0] a);
    begin
        @(posedge ACLK); #1;
        addr = a; rd_start = 1;
        @(posedge ACLK); #1;
        rd_start = 0;
    end
    endtask

    task run_write(input [31:0] a, input [31:0] d, input [3:0] s,
                   input [1:0] exp_resp, input [255:0] name);
    begin
        start_write(a, d, s);
        wait (done);
        got_resp = resp;
        if (cap_awaddr !== a)                    fail("wrong AWADDR seen by slave");
        else if (cap_wdata !== d)                fail("wrong WDATA seen by slave");
        else if (cap_wstrb !== s)                fail("wrong WSTRB seen by slave");
        else if (got_resp !== exp_resp)          fail("wrong resp at done");
        else $display("PASS  %0s", name);
        @(posedge ACLK); #1;
        if (busy) fail("busy still high after done");
    end
    endtask

    task run_read(input [31:0] a, input [31:0] d, input [1:0] exp_resp,
                  input [255:0] name);
    begin
        r_data_cfg = d;
        start_read(a);
        wait (done);
        got_rdata = rdata; got_resp = resp;
        if (cap_araddr !== a)                    fail("wrong ARADDR seen by slave");
        else if (got_rdata !== d)                fail("wrong rdata at done");
        else if (got_resp !== exp_resp)          fail("wrong resp at done");
        else $display("PASS  %0s", name);
        @(posedge ACLK); #1;
        if (busy) fail("busy still high after done");
    end
    endtask

    task set_delays(input integer aw, input integer w, input integer b,
                    input integer ar, input integer r);
    begin
        aw_delay = aw; w_delay = w; b_delay = b; ar_delay = ar; r_delay = r;
    end
    endtask

    //--------------------------------------------------------------------------
    // Tests
    //--------------------------------------------------------------------------
    integer ar_before, aw_before;

    initial begin
        $dumpfile("axi_master.vcd"); $dumpvars(0, tb_axi4_lite_master);

        // Test 1: outputs are idle while in reset
        #12;
        if (AWVALID || WVALID || ARVALID || BREADY || RREADY || busy || done)
            fail("outputs not idle during reset");
        else $display("PASS  idle outputs during reset");
        repeat (3) @(posedge ACLK);
        ARESETN = 1;
        @(posedge ACLK); #1;
        if (AWVALID || WVALID || ARVALID || BREADY || RREADY || busy)
            fail("outputs not idle after reset");
        else $display("PASS  idle outputs after reset release");

        // Test 2: simple write, everything instant
        set_delays(0, 0, 0, 0, 0);
        run_write(32'h0000_0004, 32'hDEADBEEF, 4'hF, 2'b00, "write, no delays");

        // Test 3: address accepted late, data first
        set_delays(4, 0, 0, 0, 0);
        run_write(32'h0000_0008, 32'h12345678, 4'hF, 2'b00, "write, AW slower than W");

        // Test 4: data accepted late, address first
        set_delays(0, 4, 0, 0, 0);
        run_write(32'h0000_000C, 32'hCAFEBABE, 4'b0101, 2'b00, "write, W slower than AW");

        // Test 5: slow response + error response
        set_delays(1, 2, 6, 0, 0);
        b_resp_cfg = 2'b10;
        run_write(32'h0000_0040, 32'hFFFFFFFF, 4'hF, 2'b10, "write, slow B, SLVERR");
        b_resp_cfg = 2'b00;

        // Test 6: simple read
        set_delays(0, 0, 0, 0, 0);
        run_read(32'h0000_0004, 32'hA5A5A5A5, 2'b00, "read, no delays");

        // Test 7: slow address accept, slow data, error response
        set_delays(0, 0, 0, 3, 5);
        r_resp_cfg = 2'b10;
        run_read(32'h0000_0040, 32'h0, 2'b10, "read, slow AR and R, SLVERR");
        r_resp_cfg = 2'b00;

        // Test 8: a start pulse while busy must be ignored
        set_delays(3, 3, 5, 0, 0);
        aw_before = aw_count; ar_before = ar_count;
        start_write(32'h0, 32'h11112222, 4'hF);
        @(posedge ACLK); #1; rd_start = 1;          // try to sneak in a read
        @(posedge ACLK); #1; rd_start = 0;
        wait (done);
        repeat (5) @(posedge ACLK);
        if (ar_count !== ar_before)      fail("start while busy was NOT ignored");
        else if (aw_count !== aw_before + 1) fail("unexpected number of writes");
        else $display("PASS  start while busy is ignored");

        // Test 9: back-to-back mixed transactions with random-ish delays
        set_delays(2, 1, 3, 2, 1);
        run_write(32'h0, 32'h0000_0001, 4'hF, 2'b00, "back-to-back write 1");
        run_read (32'h0, 32'h0000_0001, 2'b00,       "back-to-back read 1");
        set_delays(1, 3, 0, 0, 4);
        run_write(32'h4, 32'h0000_0002, 4'hF, 2'b00, "back-to-back write 2");
        run_read (32'h4, 32'h0000_0002, 2'b00,       "back-to-back read 2");

        if (errors == 0) $display("\nALL TESTS PASSED");
        else             $display("\n%0d TEST(S) FAILED", errors);
        $finish;
    end

    initial begin #200000; $display("TIMEOUT"); $finish; end
endmodule
