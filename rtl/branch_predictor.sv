`timescale 1ns/1ps

module branch_predictor #(
  parameter int BHT_ENTRIES = 64,
  parameter int BTB_ENTRIES = 32
) (
  input  logic        clk,
  input  logic        rst_n,
  // IF Prediction Lookup
  input  logic [31:0] if_pc_i,
  output logic        pred_taken_o,
  output logic [31:0] pred_target_o,
  // EX Resolution Update
  input  logic        upd_en_i,
  input  logic        upd_is_cond_i,
  input  logic        upd_is_uncond_i,
  input  logic [31:0] upd_pc_i,
  input  logic        upd_taken_i,
  input  logic [31:0] upd_target_i
);

  localparam int BHT_BITS = $clog2(BHT_ENTRIES);
  localparam int BTB_BITS = $clog2(BTB_ENTRIES);
  localparam int TAG_BITS = 32 - 2 - BTB_BITS; // pc[31 : BTB_BITS+2]

  // 2-bit saturating counters (reset to 2'b01 = Weakly Not Taken)
  logic [1:0] bht_q [0:BHT_ENTRIES-1];

  // Direct-mapped BTB
  logic [BTB_ENTRIES-1:0] btb_valid_q;
  logic [BTB_ENTRIES-1:0] btb_uncond_q;
  logic [TAG_BITS-1:0]    btb_tag_q    [0:BTB_ENTRIES-1];
  logic [29:0]            btb_target_q [0:BTB_ENTRIES-1]; // target[31:2]

  logic [BHT_BITS-1:0] if_bht_idx;
  logic [BTB_BITS-1:0] if_btb_idx;
  logic [TAG_BITS-1:0] if_btb_tag;
  logic                btb_hit;
  logic                bht_pred;

  logic [BHT_BITS-1:0] upd_bht_idx;
  logic [BTB_BITS-1:0] upd_btb_idx;
  logic [TAG_BITS-1:0] upd_btb_tag;
  logic [1:0]          cur_cnt;
  logic [1:0]          next_cnt;
  logic                _unused_align;

  integer i;

  assign _unused_align = &{1'b0, if_pc_i[1:0], upd_pc_i[1:0], upd_target_i[1:0]};

  assign if_bht_idx = if_pc_i[BHT_BITS+1 : 2];
  assign if_btb_idx = if_pc_i[BTB_BITS+1 : 2];
  assign if_btb_tag = if_pc_i[31 : BTB_BITS+2];

  assign upd_bht_idx = upd_pc_i[BHT_BITS+1 : 2];
  assign upd_btb_idx = upd_pc_i[BTB_BITS+1 : 2];
  assign upd_btb_tag = upd_pc_i[31 : BTB_BITS+2];

  always_comb begin
    btb_hit       = btb_valid_q[if_btb_idx] && (btb_tag_q[if_btb_idx] == if_btb_tag);
    bht_pred      = bht_q[if_bht_idx][1];
    pred_taken_o  = btb_hit && (btb_uncond_q[if_btb_idx] || bht_pred);
    pred_target_o = {btb_target_q[if_btb_idx], 2'b00};
  end

  always_comb begin
    cur_cnt = bht_q[upd_bht_idx];
    if (upd_taken_i) begin
      next_cnt = (cur_cnt == 2'b11) ? 2'b11 : (cur_cnt + 2'b01);
    end else begin
      next_cnt = (cur_cnt == 2'b00) ? 2'b00 : (cur_cnt - 2'b01);
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      btb_valid_q  <= '0;
      btb_uncond_q <= '0;
      for (i = 0; i < BHT_ENTRIES; i = i + 1) begin
        bht_q[i] <= 2'b01;
      end
      for (i = 0; i < BTB_ENTRIES; i = i + 1) begin
        btb_tag_q[i]    <= '0;
        btb_target_q[i] <= 30'd0;
      end
    end else if (upd_en_i) begin
      if (upd_is_cond_i) begin
        bht_q[upd_bht_idx] <= next_cnt;
      end
      if (upd_is_uncond_i || (upd_is_cond_i && upd_taken_i)) begin
        btb_valid_q[upd_btb_idx]  <= 1'b1;
        btb_uncond_q[upd_btb_idx] <= upd_is_uncond_i;
        btb_tag_q[upd_btb_idx]    <= upd_btb_tag;
        btb_target_q[upd_btb_idx] <= upd_target_i[31:2];
      end
    end
  end

endmodule
