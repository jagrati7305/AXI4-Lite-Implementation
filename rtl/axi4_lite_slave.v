//==============================================================================
// axi4_lite_slave.v
//
// A simple AXI4-Lite slave with 4 x 32-bit registers (a tiny "register file").
//
//   Address map (byte addresses)
//     0x00 -> reg0      0x04 -> reg1      0x08 -> reg2      0x0C -> reg3
//   Anything else -> SLVERR (2'b10) on the response, and nothing is written.
//
// Design idea (kept deliberately simple):
//   * Every VALID/READY pair is a handshake: data moves on a clock edge where
//     VALID == 1 and READY == 1 at the same time.
//   * Write: wait until BOTH the address (AW) and data (W) are being offered,
//     accept them together, write the register, then raise BVALID.
//   * Read : accept the address (AR), look up the register, raise RVALID.
//   * Read and write paths are completely independent.
//   * No FSM needed: each channel is just a couple of flip-flops.
//==============================================================================
module axi4_lite_slave #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32
)(
    // ---------------- Global signals ----------------
    input  wire                     ACLK,
    input  wire                     ARESETN,      // active-LOW synchronous reset

    // ---------------- Write address channel (AW) ----------------
    input  wire [ADDR_WIDTH-1:0]    AWADDR,
    input  wire                     AWVALID,
    output reg                      AWREADY,

    // ---------------- Write data channel (W) ----------------
    input  wire [DATA_WIDTH-1:0]    WDATA,
    input  wire [DATA_WIDTH/8-1:0]  WSTRB,        // one bit per byte lane
    input  wire                     WVALID,
    output reg                      WREADY,

    // ---------------- Write response channel (B) ----------------
    output reg  [1:0]               BRESP,
    output reg                      BVALID,
    input  wire                     BREADY,

    // ---------------- Read address channel (AR) ----------------
    input  wire [ADDR_WIDTH-1:0]    ARADDR,
    input  wire                     ARVALID,
    output reg                      ARREADY,

    // ---------------- Read data channel (R) ----------------
    output reg  [DATA_WIDTH-1:0]    RDATA,
    output reg  [1:0]               RRESP,
    output reg                      RVALID,
    input  wire                     RREADY
);

    // Response codes
    localparam [1:0] OKAY   = 2'b00;
    localparam [1:0] SLVERR = 2'b10;

    // ------------------------------------------------------------------
    // Register file: 4 registers. Word index = ADDR[3:2] (ignore ADDR[1:0]
    // because registers are 4-byte aligned). Any address with bits above
    // [3] set is outside our map.
    // ------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] regs [0:3];

    wire [1:0] wr_index = AWADDR[3:2];
    wire [1:0] rd_index = ARADDR[3:2];
    wire       wr_in_range = (AWADDR[ADDR_WIDTH-1:4] == 0);
    wire       rd_in_range = (ARADDR[ADDR_WIDTH-1:4] == 0);

    // A write really happens on the clock edge where all four are true:
    wire write_fire = AWVALID && AWREADY && WVALID && WREADY;
    // A read address is accepted on the edge where both are true:
    wire read_fire  = ARVALID && ARREADY;

    integer i;

    // ==================================================================
    // WRITE PATH
    // ==================================================================
    // Step 1: decide when to be ready.
    //   Raise AWREADY and WREADY (together, for one cycle) only when the
    //   master is offering BOTH address and data, and we are not still
    //   waiting for the master to take the previous response (BVALID).
    always @(posedge ACLK) begin
        if (!ARESETN) begin
            AWREADY <= 1'b0;
            WREADY  <= 1'b0;
        end else begin
            if (!AWREADY && AWVALID && WVALID && !BVALID) begin
                AWREADY <= 1'b1;
                WREADY  <= 1'b1;
            end else begin
                AWREADY <= 1'b0;
                WREADY  <= 1'b0;
            end
        end
    end

    // Step 2: perform the write and produce the response.
    always @(posedge ACLK) begin
        if (!ARESETN) begin
            BVALID <= 1'b0;
            BRESP  <= OKAY;
            for (i = 0; i < 4; i = i + 1)
                regs[i] <= {DATA_WIDTH{1'b0}};
        end else begin
            if (write_fire) begin
                if (wr_in_range) begin
                    // Byte-wise write using WSTRB
                    if (WSTRB[0]) regs[wr_index][7:0]   <= WDATA[7:0];
                    if (WSTRB[1]) regs[wr_index][15:8]  <= WDATA[15:8];
                    if (WSTRB[2]) regs[wr_index][23:16] <= WDATA[23:16];
                    if (WSTRB[3]) regs[wr_index][31:24] <= WDATA[31:24];
                    BRESP <= OKAY;
                end else begin
                    BRESP <= SLVERR;      // bad address: do not write
                end
                BVALID <= 1'b1;           // response is now available
            end else if (BVALID && BREADY) begin
                BVALID <= 1'b0;           // master took the response
            end
        end
    end

    // ==================================================================
    // READ PATH
    // ==================================================================
    // Step 1: accept the read address (one-cycle ARREADY pulse), but only
    //         if we are not still holding an unread response.
    always @(posedge ACLK) begin
        if (!ARESETN)
            ARREADY <= 1'b0;
        else if (!ARREADY && ARVALID && !RVALID)
            ARREADY <= 1'b1;
        else
            ARREADY <= 1'b0;
    end

    // Step 2: on address handshake, fetch the data and raise RVALID.
    always @(posedge ACLK) begin
        if (!ARESETN) begin
            RVALID <= 1'b0;
            RDATA  <= {DATA_WIDTH{1'b0}};
            RRESP  <= OKAY;
        end else begin
            if (read_fire) begin
                if (rd_in_range) begin
                    RDATA <= regs[rd_index];
                    RRESP <= OKAY;
                end else begin
                    RDATA <= {DATA_WIDTH{1'b0}};
                    RRESP <= SLVERR;
                end
                RVALID <= 1'b1;
            end else if (RVALID && RREADY) begin
                RVALID <= 1'b0;           // master took the data
            end
        end
    end

endmodule
