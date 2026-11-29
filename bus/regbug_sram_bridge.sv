module regbus_sram_bridge #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter RD_LATENCY = 2
)(
    input                   clk,
    input                   rst_n,

    input                   m_regbus_req_valid,
    output                  m_regbus_req_ready,
    input                   m_regbus_req_write,
    input  [ADDR_WIDTH-1:0] m_regbus_req_addr,
    input  [DATA_WIDTH-1:0] m_regbus_req_wdata,
    output                  m_regbus_ack_valid,
    input                   m_regbus_ack_ready,
    output [DATA_WIDTH-1:0] m_regbus_ack_rdata,

    output                  s_sram_rd_en,
    output                  s_sram_wr_en,
    output [ADDR_WIDTH-1:0] s_sram_addr,
    output [DATA_WIDTH-1:0] s_sram_wdata,
    input  [DATA_WIDTH-1:0] s_sram_rdata
);

    logic                  sram_wr_dly_en;
    logic                  sram_wr_dly_nxt;
    logic                  sram_wr_dly;

    logic                  sram_rd_dly_en;
    logic [RD_LATENCY:0]   sram_rd_dly_nxt;
    logic [RD_LATENCY-1:0] sram_rd_dly;
    logic                  sram_rvalid;
    logic                  sram_rvalid_path;

    logic                  sram_buffer_valid_i;
    logic                  sram_buffer_ready_i;
    logic [DATA_WIDTH-1:0] sram_buffer_data_i;
    logic                  sram_buffer_valid_o;
    logic                  sram_buffer_ready_o;
    logic [DATA_WIDTH-1:0] sram_buffer_data_o;

    assign s_sram_rd_en = !m_regbus_req_write && m_regbus_req_valid && m_regbus_req_ready;
    assign s_sram_wr_en =  m_regbus_req_write && m_regbus_req_valid && m_regbus_req_ready;
    assign s_sram_addr = m_regbus_req_valid && m_regbus_req_ready ? m_regbus_req_addr : '0;
    assign s_sram_wdata = s_sram_wr_en ? m_regbus_req_wdata : '0;

    assign m_regbus_ack_rdata = sram_buffer_valid_o ? sram_buffer_data_o : s_sram_rdata; // First in First Out.
    assign m_regbus_ack_valid = sram_buffer_valid_o || sram_rvalid || sram_wr_dly;
    assign m_regbus_req_ready = !sram_buffer_valid_o && // Read and Write OPs require BUFFER empty to secure return data.
                                !(sram_wr_dly && !m_regbus_ack_ready) && // Read and Write OPs require upstream accept last write response.
                                !(sram_rvalid && !m_regbus_ack_ready) && // Read OP requires BUFFER has enough seats for returing data.
                                !(m_regbus_req_write && sram_rvalid_path); // Write OP requires no data on the path. Also ensure in-order RW.

    assign sram_wr_dly_nxt = s_sram_wr_en;
    assign sram_wr_dly_en = s_sram_wr_en || m_regbus_ack_ready;

    always_ff @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            sram_wr_dly <= '0;
        end else if (sram_wr_dly_en) begin
            sram_wr_dly <= sram_wr_dly_nxt;
        end
    end

    assign sram_rd_dly_nxt = {sram_rd_dly[RD_LATENCY-1:0], s_sram_rd_en}; // left-shift for SRAM read path timing.
    assign sram_rd_dly_en = |sram_rd_dly_nxt;

    always_ff @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            sram_rd_dly <= '0;
        end else if (sram_rd_dly_en) begin
            sram_rd_dly <= sram_rd_dly_nxt[RD_LATENCY-1:0];
        end
    end

    assign sram_rvalid = sram_rd_dly[RD_LATENCY-1];
    assign sram_rvalid_path = |sram_rd_dly; // Indicates active return data between BUFFER and SRAM.

    assign sram_buffer_valid_i = sram_rvalid && (sram_buffer_valid_o || !m_regbus_ack_ready); // Push while BP from upstream or popping.
    assign sram_buffer_data_i = s_sram_rdata;
    assign sram_buffer_ready_o = m_regbus_ack_ready; // Data from non-empty buffer is always at the head of respones. 

    sfifo #(
        .WIDTH(DATA_WIDTH),
        .DEPTH(RD_LATENCY)
    )
    u_rdata_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .in_valid(sram_buffer_valid_i),
        .in_ready(sram_buffer_ready_i), // Not-Used COV Tag: depth covers all possible data on path.
        .in_data(sram_buffer_data_i),
        .out_valid(sram_buffer_valid_o),
        .out_ready(sram_buffer_ready_o),
        .out_data(sram_buffer_data_o)
    );

endmodule