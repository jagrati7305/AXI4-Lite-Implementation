//==============================================================================
// axi4_lite_top.v
// Connects the AXI4-Lite master directly to the AXI4-Lite slave.
// The "user" command interface of the master is exposed as the top-level
// ports, so a testbench can simply say "write this" / "read that".
//==============================================================================
module axi4_lite_top #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32
)(
    input  wire                     ACLK,
    input  wire                     ARESETN,

    // user command interface (goes to the master)
    input  wire                     wr_start,
    input  wire                     rd_start,
    input  wire [ADDR_WIDTH-1:0]    addr,
    input  wire [DATA_WIDTH-1:0]    wdata,
    input  wire [DATA_WIDTH/8-1:0]  wstrb,
    output wire                     busy,
    output wire                     done,
    output wire [DATA_WIDTH-1:0]    rdata,
    output wire [1:0]               resp
);

    // The AXI4-Lite bus between master and slave
    wire [ADDR_WIDTH-1:0]   AWADDR, ARADDR;
    wire [DATA_WIDTH-1:0]   WDATA, RDATA;
    wire [DATA_WIDTH/8-1:0] WSTRB;
    wire [1:0]              BRESP, RRESP;
    wire AWVALID, AWREADY, WVALID, WREADY, BVALID, BREADY;
    wire ARVALID, ARREADY, RVALID, RREADY;

    axi4_lite_master #(ADDR_WIDTH, DATA_WIDTH) u_master (
        .ACLK(ACLK), .ARESETN(ARESETN),
        .wr_start(wr_start), .rd_start(rd_start),
        .addr(addr), .wdata(wdata), .wstrb(wstrb),
        .busy(busy), .done(done), .rdata(rdata), .resp(resp),
        .AWADDR(AWADDR), .AWVALID(AWVALID), .AWREADY(AWREADY),
        .WDATA(WDATA),   .WSTRB(WSTRB), .WVALID(WVALID), .WREADY(WREADY),
        .BRESP(BRESP),   .BVALID(BVALID), .BREADY(BREADY),
        .ARADDR(ARADDR), .ARVALID(ARVALID), .ARREADY(ARREADY),
        .RDATA(RDATA),   .RRESP(RRESP), .RVALID(RVALID), .RREADY(RREADY)
    );

    axi4_lite_slave #(ADDR_WIDTH, DATA_WIDTH) u_slave (
        .ACLK(ACLK), .ARESETN(ARESETN),
        .AWADDR(AWADDR), .AWVALID(AWVALID), .AWREADY(AWREADY),
        .WDATA(WDATA),   .WSTRB(WSTRB), .WVALID(WVALID), .WREADY(WREADY),
        .BRESP(BRESP),   .BVALID(BVALID), .BREADY(BREADY),
        .ARADDR(ARADDR), .ARVALID(ARVALID), .ARREADY(ARREADY),
        .RDATA(RDATA),   .RRESP(RRESP), .RVALID(RVALID), .RREADY(RREADY)
    );

endmodule
