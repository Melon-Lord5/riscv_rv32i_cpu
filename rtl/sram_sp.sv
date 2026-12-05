`timescale 1ns/1ps

module sram_sp #(
  parameter int DEPTH   = 512,
  parameter int DATA_W  = 32,
  parameter int BYTE_EN = 1,
  parameter int ADDR_W  = $clog2(DEPTH),
  parameter int STRB_W  = (BYTE_EN != 0) ? (DATA_W / 8) : 1
) (
  input  logic               clk,
  input  logic               en_i,
  input  logic [STRB_W-1:0]  we_i,
  input  logic [ADDR_W-1:0]  addr_i,
  input  logic [DATA_W-1:0]  wdata_i,
  output logic [DATA_W-1:0]  rdata_o
);

  logic [DATA_W-1:0] mem [0:DEPTH-1];
  integer b;

  always_ff @(posedge clk) begin
    if (en_i) begin
      if (BYTE_EN != 0) begin
        for (b = 0; b < STRB_W; b = b + 1) begin
          if (we_i[b]) begin
            mem[addr_i][b*8 +: 8] <= wdata_i[b*8 +: 8];
          end
        end
      end else begin
        if (we_i[0]) begin
          mem[addr_i] <= wdata_i;
        end
      end
      rdata_o <= mem[addr_i];
    end
  end

endmodule
