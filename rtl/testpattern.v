// ---------------------------------------------------------------------
// File name   : testpattern.v
// Based on    : Gowin/Caojie HDMI test pattern example
//
// Pipeline overview (N = 5 stages aligned to O_de = Pout_de_dn[4]):
//   Stage 0 (Pout_de_dn[0]): Detect De_pos / Vs_pos edges
//   Stage 1 (Pout_de_dn[1]): Track exact visible (De_hcnt, De_vcnt) & cell indices
//   Stage 2 (Pout_de_dn[2]): Register grid borders & grid[cell_x][cell_y] lookup
//   Stage 3 (Pout_de_dn[3]): Select 24-bit BGR pixel color (Net_grid)
//   Stage 4 (Pout_de_dn[4]): Drive output register (Data_tmp) with O_de/O_hs/O_vs
// ---------------------------------------------------------------------

module testpattern #(
    parameter [26:0] GEN_TICKS = 27'd74_249_999  // 1.0 s per generation at 74.25 MHz
) (
    input             I_pxl_clk,   // pixel clock (74.25 MHz)
    input             I_rst_n,     // reset, active low
    input      [ 2:0] I_mode,      // pattern/seed select (wired from I_key)
    input      [ 7:0] I_single_r,  // unused
    input      [ 7:0] I_single_g,  // unused
    input      [ 7:0] I_single_b,  // unused
    input      [11:0] I_h_total,   // horizontal total time
    input      [11:0] I_h_sync,    // horizontal sync time
    input      [11:0] I_h_bporch,  // horizontal back porch
    input      [11:0] I_h_res,     // horizontal visible resolution (1280)
    input      [11:0] I_v_total,   // vertical total time
    input      [11:0] I_v_sync,    // vertical sync time
    input      [11:0] I_v_bporch,  // vertical back porch
    input      [11:0] I_v_res,     // vertical visible resolution (720)
    input             I_hs_pol,    // HS polarity
    input             I_vs_pol,    // VS polarity
    output            O_de,
    output reg        O_hs,
    output reg        O_vs,
    output     [ 7:0] O_data_r,
    output     [ 7:0] O_data_g,
    output     [ 7:0] O_data_b
);

  // Colors in {B, G, R} order (24 bits)
  localparam [23:0] WHITE = {8'd255, 8'd255, 8'd255};
  localparam [23:0] RED = {8'd0, 8'd0, 8'd255};
  localparam [23:0] BLACK = {8'd0, 8'd0, 8'd0};

  localparam integer N = 5;

  //====================================================
  // PART 1: Frame timing (whole frame including blanking)
  reg  [ 11:0] V_cnt;
  reg  [ 11:0] H_cnt;

  wire         Pout_de_w;
  wire         Pout_hs_w;
  wire         Pout_vs_w;

  reg  [N-1:0] Pout_de_dn;
  reg  [N-1:0] Pout_hs_dn;
  reg  [N-1:0] Pout_vs_dn;

  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) H_cnt <= 12'd0;
    else if (H_cnt >= (I_h_total - 1'b1)) H_cnt <= 12'd0;
    else H_cnt <= H_cnt + 12'd1;
  end

  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) V_cnt <= 12'd0;
    else if ((V_cnt >= (I_v_total - 1'b1)) && (H_cnt >= (I_h_total - 1'b1))) V_cnt <= 12'd0;
    else if (H_cnt >= (I_h_total - 1'b1)) V_cnt <= V_cnt + 12'd1;
  end

  assign Pout_de_w = ((H_cnt >= (I_h_sync + I_h_bporch)) && (H_cnt <= (I_h_sync + I_h_bporch + I_h_res - 1'b1))) &&
                     ((V_cnt >= (I_v_sync + I_v_bporch)) && (V_cnt <= (I_v_sync + I_v_bporch + I_v_res - 1'b1)));
  assign Pout_hs_w = ~((H_cnt >= 12'd0) && (H_cnt <= (I_h_sync - 1'b1)));
  assign Pout_vs_w = ~((V_cnt >= 12'd0) && (V_cnt <= (I_v_sync - 1'b1)));

  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) begin
      Pout_de_dn <= {N{1'b0}};
      Pout_hs_dn <= {N{1'b1}};
      Pout_vs_dn <= {N{1'b1}};
    end else begin
      Pout_de_dn <= {Pout_de_dn[N-2:0], Pout_de_w};
      Pout_hs_dn <= {Pout_hs_dn[N-2:0], Pout_hs_w};
      Pout_vs_dn <= {Pout_vs_dn[N-2:0], Pout_vs_w};
    end
  end

  assign O_de = Pout_de_dn[4];

  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) begin
      O_hs <= 1'b1;
      O_vs <= 1'b1;
    end else begin
      O_hs <= I_hs_pol ? ~Pout_hs_dn[3] : Pout_hs_dn[3];
      O_vs <= I_vs_pol ? ~Pout_vs_dn[3] : Pout_vs_dn[3];
    end
  end

  //====================================================
  // PART 2: Visible pixel & cell coordinates (valid during Pout_de_dn[1])
  wire        De_pos = !Pout_de_dn[1] && Pout_de_dn[0];
  wire        De_neg = Pout_de_dn[1] && !Pout_de_dn[0];
  wire        Vs_pos = !Pout_vs_dn[1] && Pout_vs_dn[0];

  reg  [11:0] De_hcnt;  // 0..1279
  reg  [11:0] De_vcnt;  // 0..719
  reg  [ 6:0] sub_x;  // 0..79 (80 px per cell)
  reg  [ 5:0] sub_y;  // 0..44 (45 px per cell)
  reg  [ 3:0] cell_x;  // 0..15
  reg  [ 3:0] cell_y;  // 0..15

  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) begin
      De_hcnt <= 12'd0;
      sub_x   <= 7'd0;
      cell_x  <= 4'd0;
    end else if (De_pos) begin
      De_hcnt <= 12'd0;
      sub_x   <= 7'd0;
      cell_x  <= 4'd0;
    end else if (Pout_de_dn[1]) begin
      De_hcnt <= De_hcnt + 12'd1;
      if (sub_x == 7'd79) begin
        sub_x  <= 7'd0;
        cell_x <= cell_x + 4'd1;
      end else begin
        sub_x <= sub_x + 7'd1;
      end
    end
  end

  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) begin
      De_vcnt <= 12'd0;
      sub_y   <= 6'd0;
      cell_y  <= 4'd0;
    end else if (Vs_pos) begin
      De_vcnt <= 12'd0;
      sub_y   <= 6'd0;
      cell_y  <= 4'd0;
    end else if (De_neg) begin
      De_vcnt <= De_vcnt + 12'd1;
      if (sub_y == 6'd44) begin
        sub_y  <= 6'd0;
        cell_y <= cell_y + 4'd1;
      end else begin
        sub_y <= sub_y + 6'd1;
      end
    end
  end

  //====================================================
  // PART 3: Grid rendering (Stage 2 lookup -> Stage 3 color)
  reg        grid                               [0:15][0:15];
  reg        Net_h_trig;
  reg        Net_v_trig;
  reg        cell_alive;
  reg [23:0] Net_grid;
  reg [23:0] Data_tmp  /*synthesis syn_keep=1*/;

  // Stage 2: Sample border flags and cell state using Stage 1 coordinates
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) begin
      Net_h_trig <= 1'b0;
      Net_v_trig <= 1'b0;
      cell_alive <= 1'b0;
    end else if (Pout_de_dn[1]) begin
      Net_h_trig <= (sub_x == 7'd0) || (De_hcnt == (I_h_res - 1'b1));
      Net_v_trig <= (sub_y == 6'd0) || (De_vcnt == (I_v_res - 1'b1));
      cell_alive <= grid[cell_x][cell_y];
    end else begin
      Net_h_trig <= 1'b0;
      Net_v_trig <= 1'b0;
      cell_alive <= 1'b0;
    end
  end

  // Stage 3: Mux final pixel color aligned with Pout_de_dn[2]
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) Net_grid <= BLACK;
    else if (Pout_de_dn[2]) begin
      if (Net_h_trig || Net_v_trig) Net_grid <= RED;
      else Net_grid <= cell_alive ? WHITE : BLACK;
    end else begin
      Net_grid <= BLACK;
    end
  end

  //====================================================
  // PART 4: Toroidal 16x16 Game of Life state update
  reg [26:0] clk_count;

  always @(posedge I_pxl_clk or negedge I_rst_n) begin : update_block
    integer x_pos, y_pos, sum;
    reg [3:0] xm, xp, ym, yp;

    if (!I_rst_n) begin
      clk_count <= 27'd0;
      for (x_pos = 0; x_pos < 16; x_pos = x_pos + 1)
      for (y_pos = 0; y_pos < 16; y_pos = y_pos + 1)
      grid[x_pos][y_pos] <= (((x_pos * 5 + y_pos * 11) % 7) < 3);
    end else begin
      if (clk_count == GEN_TICKS) begin
        for (x_pos = 0; x_pos < 16; x_pos = x_pos + 1) begin
          for (y_pos = 0; y_pos < 16; y_pos = y_pos + 1) begin
            xm = x_pos[3:0] - 4'd1;
            xp = x_pos[3:0] + 4'd1;
            ym = y_pos[3:0] - 4'd1;
            yp = y_pos[3:0] + 4'd1;
            sum = grid[xm][ym] + grid[xm][y_pos] + grid[xm][yp] +
                  grid[x_pos][ym] + grid[x_pos][yp] +
                  grid[xp][ym] + grid[xp][y_pos] + grid[xp][yp];
            if (grid[x_pos][y_pos]) grid[x_pos][y_pos] <= (sum == 2 || sum == 3);
            else grid[x_pos][y_pos] <= (sum == 3);
          end
        end
        clk_count <= 27'd0;
      end else begin
        clk_count <= clk_count + 27'd1;
      end
    end
  end

  //====================================================
  // PART 5: Output register (Stage 4, aligned with O_de = Pout_de_dn[4])
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) Data_tmp <= BLACK;
    else Data_tmp <= Net_grid;
  end

  assign O_data_r = Data_tmp[7:0];
  assign O_data_g = Data_tmp[15:8];
  assign O_data_b = Data_tmp[23:16];

endmodule

