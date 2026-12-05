`timescale 1ns/1ps

module kogge_stone_adder32 (
  input  logic [31:0] a_i,
  input  logic [31:0] b_i,
  input  logic        sub_i,
  output logic [31:0] sum_o,
  output logic        cout_o
);

  logic [31:0] b_eff;
  logic [31:0] p0, g0;
  logic [31:0] p1, g1;
  logic [31:0] p2, g2;
  logic [31:0] p3, g3;
  logic [31:0] p4, g4;
  logic [31:0] p5, g5;
  logic [32:0] c;

  integer i;

  always_comb begin
    b_eff = sub_i ? ~b_i : b_i;
    p0    = a_i ^ b_eff;
    g0    = a_i & b_eff;

    // Stage 1: distance 1
    p1[0] = p0[0];
    g1[0] = g0[0];
    for (i = 1; i < 32; i = i + 1) begin
      g1[i] = g0[i] | (p0[i] & g0[i-1]);
      p1[i] = p0[i] & p0[i-1];
    end

    // Stage 2: distance 2
    for (i = 0; i < 2; i = i + 1) begin
      g2[i] = g1[i];
      p2[i] = p1[i];
    end
    for (i = 2; i < 32; i = i + 1) begin
      g2[i] = g1[i] | (p1[i] & g1[i-2]);
      p2[i] = p1[i] & p1[i-2];
    end

    // Stage 3: distance 4
    for (i = 0; i < 4; i = i + 1) begin
      g3[i] = g2[i];
      p3[i] = p2[i];
    end
    for (i = 4; i < 32; i = i + 1) begin
      g3[i] = g2[i] | (p2[i] & g2[i-4]);
      p3[i] = p2[i] & p2[i-4];
    end

    // Stage 4: distance 8
    for (i = 0; i < 8; i = i + 1) begin
      g4[i] = g3[i];
      p4[i] = p3[i];
    end
    for (i = 8; i < 32; i = i + 1) begin
      g4[i] = g3[i] | (p3[i] & g3[i-8]);
      p4[i] = p3[i] & p3[i-8];
    end

    // Stage 5: distance 16
    for (i = 0; i < 16; i = i + 1) begin
      g5[i] = g4[i];
      p5[i] = p4[i];
    end
    for (i = 16; i < 32; i = i + 1) begin
      g5[i] = g4[i] | (p4[i] & g4[i-16]);
      p5[i] = p4[i] & p4[i-16];
    end

    // Carry injection and final sum
    c[0] = sub_i;
    for (i = 0; i < 32; i = i + 1) begin
      c[i+1] = g5[i] | (p5[i] & sub_i);
    end
    sum_o  = p0 ^ c[31:0];
    cout_o = c[32];
  end

endmodule
