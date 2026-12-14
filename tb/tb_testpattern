`timescale 1ns / 1ps

module tb_testpattern;

  // 720p60 timing parameters (74.25 MHz pixel clock)
  localparam [11:0] H_SYNC   = 12'd40;
  localparam [11:0] H_BPORCH = 12'd220;
  localparam [11:0] H_RES    = 12'd1280;
  localparam [11:0] H_TOTAL  = 12'd1650;

  localparam [11:0] V_SYNC   = 12'd5;
  localparam [11:0] V_BPORCH = 12'd20;
  localparam [11:0] V_RES    = 12'd720;
  localparam [11:0] V_TOTAL  = 12'd750;

  // Fast simulation override: 1 generation every 2 frames (2 * 1650 * 750 = 2,475,000 clocks)
  localparam [26:0] SIM_GEN_TICKS = 27'd2_474_999;

  reg         clk = 1'b0;
  reg         rst_n = 1'b0;
  wire        o_de;
  wire        o_hs;
  wire        o_vs;
  wire [ 7:0] o_r;
  wire [ 7:0] o_g;
  wire [ 7:0] o_b;

  // 74.25 MHz clock -> period = 13.468 ns
  always #6.734 clk = ~clk;

  testpattern #(
      .GEN_TICKS(SIM_GEN_TICKS)
  ) dut (
      .I_pxl_clk (clk),
      .I_rst_n   (rst_n),
      .I_mode    (3'd0),
      .I_single_r(8'd0),
      .I_single_g(8'd0),
      .I_single_b(8'd0),
      .I_h_total (H_TOTAL),
      .I_h_sync  (H_SYNC),
      .I_h_bporch(H_BPORCH),
      .I_h_res   (H_RES),
      .I_v_total (V_TOTAL),
      .I_v_sync  (V_SYNC),
      .I_v_bporch(V_BPORCH),
      .I_v_res   (V_RES),
      .I_hs_pol  (1'b0),
      .I_vs_pol  (1'b0),
      .O_de      (o_de),
      .O_hs      (o_hs),
      .O_vs      (o_vs),
      .O_data_r  (o_r),
      .O_data_g  (o_g),
      .O_data_b  (o_b)
  );

  // Track output visible pixel coordinates from O_de and O_vs
  integer out_x = 0;
  integer out_y = 0;
  reg     o_de_d = 1'b0;
  reg     o_vs_d = 1'b1;

  always @(posedge clk) begin
    o_de_d <= o_de;
    o_vs_d <= o_vs;

    if (!o_vs_d && o_vs) begin
      out_y <= 0;
    end else if (o_de_d && !o_de) begin
      out_y <= out_y + 1;
    end

    if (!o_de_d && o_de) begin
      out_x <= 1;
    end else if (o_de) begin
      out_x <= out_x + 1;
    end else begin
      out_x <= 0;
    end

    // Pipeline alignment check: every 80th x or 45th y (plus right/bottom edge) must be RED
    if (rst_n && o_de) begin
      if ((out_x % 80 == 0) || (out_x == H_RES - 1) || (out_y % 45 == 0) || (out_y == V_RES - 1)) begin
        if ({o_r, o_g, o_b} !== 24'hFF0000) begin
          $display("ERROR at (%0d, %0d): expected RED border, got RGB=%h", out_x, out_y, {o_r, o_g, o_b});
        end
      end
    end
  end

  initial begin
    $dumpfile("sim/wave.vcd");
    $dumpvars(0, tb_testpattern);

    // Hold reset for 10 clock cycles
    rst_n = 1'b0;
    repeat (10) @(posedge clk);
    rst_n = 1'b1;

    // Run for 6 full frames (Generation 0 -> Generation 1 -> Generation 2)
    repeat (6 * H_TOTAL * V_TOTAL) @(posedge clk);

    $display("Simulation finished. Final cell [0][0] = %b", dut.grid[0][0]);
    $finish;
  end

endmodule
