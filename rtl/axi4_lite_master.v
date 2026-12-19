//==============================================================================
// axi4_lite_master.v
//
// A simple AXI4-Lite master. A "user" (testbench or other logic) tells it what
// to do through a very small command interface; the master turns each command
// into a full AXI4-Lite transaction.
//
// User interface
//   wr_start / rd_start : pulse for ONE cycle to begin a write / read
//   addr, wdata, wstrb  : transaction info (sampled when start is pulsed)
//   busy                : high while a transaction is in progress
//   done                : one-cycle pulse when the transaction has finished
//   rdata               : data read (valid when done pulses after a read)
//   resp                : AXI response (00 = OKAY, 10 = SLVERR) valid at done
//
// FSM
//            wr_start                all AW/W accepted        BVALID
//   IDLE ------------> WRITE -------------------------> WRESP -------> IDLE
//     |  rd_start                ARREADY                  RVALID
//     +-----------> READ_ADDR ------------> READ_DATA ------------> IDLE
//==============================================================================
module axi4_lite_master #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32
)(
    input  wire                     ACLK,
    input  wire                     ARESETN,

    // ---------------- User command interface ----------------
    input  wire                     wr_start,
    input  wire                     rd_start,
    input  wire [ADDR_WIDTH-1:0]    addr,
    input  wire [DATA_WIDTH-1:0]    wdata,
    input  wire [DATA_WIDTH/8-1:0]  wstrb,
    output wire                     busy,
    output reg                      done,
    output reg  [DATA_WIDTH-1:0]    rdata,
    output reg  [1:0]               resp,

    // ---------------- AXI4-Lite master port ----------------
    output reg  [ADDR_WIDTH-1:0]    AWADDR,
    output reg                      AWVALID,
    input  wire                     AWREADY,

    output reg  [DATA_WIDTH-1:0]    WDATA,
    output reg  [DATA_WIDTH/8-1:0]  WSTRB,
    output reg                      WVALID,
    input  wire                     WREADY,

    input  wire [1:0]               BRESP,
    input  wire                     BVALID,
    output reg                      BREADY,

    output reg  [ADDR_WIDTH-1:0]    ARADDR,
    output reg                      ARVALID,
    input  wire                     ARREADY,

    input  wire [DATA_WIDTH-1:0]    RDATA,
    input  wire [1:0]               RRESP,
    input  wire                     RVALID,
    output reg                      RREADY
);

    // State encoding
    localparam [2:0] IDLE      = 3'd0,
                     WRITE     = 3'd1,   // offering AW and W
                     WRESP     = 3'd2,   // waiting for B
                     READ_ADDR = 3'd3,   // offering AR
                     READ_DATA = 3'd4;   // waiting for R

    reg [2:0] state;

    assign busy = (state != IDLE);

    // In the WRITE state AW and W may be accepted on different cycles, so each
    // one drops its VALID independently. A channel is "finished" when its VALID
    // is already low, or is being accepted right now.
    wire aw_finished = !AWVALID || AWREADY;
    wire w_finished  = !WVALID  || WREADY;

    always @(posedge ACLK) begin
        if (!ARESETN) begin
            state   <= IDLE;
            done    <= 1'b0;
            rdata   <= {DATA_WIDTH{1'b0}};
            resp    <= 2'b00;
            AWADDR  <= {ADDR_WIDTH{1'b0}};  AWVALID <= 1'b0;
            WDATA   <= {DATA_WIDTH{1'b0}};  WSTRB   <= {(DATA_WIDTH/8){1'b0}};
            WVALID  <= 1'b0;
            BREADY  <= 1'b0;
            ARADDR  <= {ADDR_WIDTH{1'b0}};  ARVALID <= 1'b0;
            RREADY  <= 1'b0;
        end else begin
            done <= 1'b0;                    // default: done is a 1-cycle pulse

            case (state)
                // -------------------------------------------------------
                IDLE: begin
                    if (wr_start) begin
                        AWADDR  <= addr;   AWVALID <= 1'b1;
                        WDATA   <= wdata;  WSTRB   <= wstrb;  WVALID <= 1'b1;
                        state   <= WRITE;
                    end else if (rd_start) begin
                        ARADDR  <= addr;   ARVALID <= 1'b1;
                        state   <= READ_ADDR;
                    end
                end
                // -------------------------------------------------------
                WRITE: begin
                    // drop each VALID once its handshake has happened
                    if (AWVALID && AWREADY) AWVALID <= 1'b0;
                    if (WVALID  && WREADY ) WVALID  <= 1'b0;
                    // both done -> wait for the write response
                    if (aw_finished && w_finished) begin
                        BREADY <= 1'b1;
                        state  <= WRESP;
                    end
                end
                // -------------------------------------------------------
                WRESP: begin
                    if (BVALID && BREADY) begin      // B handshake
                        BREADY <= 1'b0;
                        resp   <= BRESP;
                        done   <= 1'b1;
                        state  <= IDLE;
                    end
                end
                // -------------------------------------------------------
                READ_ADDR: begin
                    if (ARVALID && ARREADY) begin    // AR handshake
                        ARVALID <= 1'b0;
                        RREADY  <= 1'b1;
                        state   <= READ_DATA;
                    end
                end
                // -------------------------------------------------------
                READ_DATA: begin
                    if (RVALID && RREADY) begin      // R handshake
                        RREADY <= 1'b0;
                        rdata  <= RDATA;
                        resp   <= RRESP;
                        done   <= 1'b1;
                        state  <= IDLE;
                    end
                end
                // -------------------------------------------------------
                default: state <= IDLE;
            endcase
        end
    end

endmodule
