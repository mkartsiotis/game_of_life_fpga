// ---------------------------------------------------------------------
// File name   : testpattern.v   (CLEANED: grid pattern only)
// Based on    : Gowin/Caojie HDMI test pattern example
//
// What this file does:
//   PART 1: count through the whole frame and make HS / VS / DE signals
//   PART 2: count only the VISIBLE pixels -> (x, y) = (De_hcnt, De_vcnt)
//   PART 3: decide the color of each pixel from (x, y)   <-- the grid
//   PART 4: send the color out
// ---------------------------------------------------------------------

module testpattern (
    input             I_pxl_clk,   //pixel clock (74.25 MHz)
    input             I_rst_n,     //reset, active low
    input      [ 2:0] I_mode,      //UNUSED for now (kept so video_top.v still compiles)
    input      [ 7:0] I_single_r,  //UNUSED for now
    input      [ 7:0] I_single_g,  //UNUSED for now
    input      [ 7:0] I_single_b,  //UNUSED for now
    input      [11:0] I_h_total,   //hor total time
    input      [11:0] I_h_sync,    //hor sync time
    input      [11:0] I_h_bporch,  //hor back porch
    input      [11:0] I_h_res,     //hor resolution (visible)
    input      [11:0] I_v_total,   //ver total time
    input      [11:0] I_v_sync,    //ver sync time
    input      [11:0] I_v_bporch,  //ver back porch
    input      [11:0] I_v_res,     //ver resolution (visible)
    input             I_hs_pol,    //HS polarity
    input             I_vs_pol,    //VS polarity
    output            O_de,
    output reg        O_hs,
    output reg        O_vs,
    output     [ 7:0] O_data_r,
    output     [ 7:0] O_data_g,
    output     [ 7:0] O_data_b
);

  //====================================================
  // Colors, in {B,G,R} order (24 bits)
  localparam WHITE = {8'd255, 8'd255, 8'd255};
  localparam RED = {8'd0, 8'd0, 8'd255};
  localparam BLACK = {8'd0, 8'd0, 8'd0};

  localparam N = 5;  // delay the sync signals by N clocks

  //====================================================
  // Signals
  reg  [ 11:0] V_cnt;  // line counter, whole frame (0..749)
  reg  [ 11:0] H_cnt;  // pixel counter, whole line (0..1649)

  wire         Pout_de_w;  // raw DE / HS / VS, before delay
  wire         Pout_hs_w;
  wire         Pout_vs_w;

  reg  [N-1:0] Pout_de_dn;  // delayed copies (shift registers)
  reg  [N-1:0] Pout_hs_dn;
  reg  [N-1:0] Pout_vs_dn;

  wire         De_pos;  // DE rising edge  = start of a visible line
  wire         De_neg;  // DE falling edge = end of a visible line
  wire         Vs_pos;  // VS rising edge  = start of a new frame

  reg  [ 11:0] De_hcnt;  // x position, visible pixels only (0..1279)
  reg  [ 11:0] De_vcnt;  // y position, visible lines only  (0..719)

  reg          Net_h_trig;  // 1 when x is on a vertical line
  reg          Net_v_trig;  // 1 when y is on a horizontal line
  wire [  1:0] Net_pos;
  reg  [ 23:0] Net_grid;  // color chosen for this pixel

  reg  [ 23:0] Data_tmp  /*synthesis syn_keep=1*/;  // final output register
  // GRID
  reg          grid                                                         [0:15][0:15];
  //====================================================
  //PART 0: Populate the array
  //Mapping colour function
  function colour_pixel;
    input reg [11:0] x;
    input reg [11:0] y;
    begin
      colour_pixel = grid[(x/80)][y/45];
    end
  endfunction
  // PART 1: frame timing (H_cnt / V_cnt count the WHOLE frame, margins included)
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) H_cnt <= 12'd0;
    else if (H_cnt >= (I_h_total - 1'b1)) H_cnt <= 12'd0;
    else H_cnt <= H_cnt + 1'b1;
  end

  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) V_cnt <= 12'd0;
    else if ((V_cnt >= (I_v_total - 1'b1)) && (H_cnt >= (I_h_total - 1'b1))) V_cnt <= 12'd0;
    else if (H_cnt >= (I_h_total - 1'b1)) V_cnt <= V_cnt + 1'b1;
    else V_cnt <= V_cnt;
  end

  // DE = 1 only inside the visible window; HS / VS = 0 only during their sync pulse
  assign Pout_de_w = ((H_cnt >= (I_h_sync+I_h_bporch)) & (H_cnt <= (I_h_sync+I_h_bporch+I_h_res-1'b1))) &
                   ((V_cnt >= (I_v_sync+I_v_bporch)) & (V_cnt <= (I_v_sync+I_v_bporch+I_v_res-1'b1)));
  assign Pout_hs_w = ~((H_cnt >= 12'd0) & (H_cnt <= (I_h_sync - 1'b1)));
  assign Pout_vs_w = ~((V_cnt >= 12'd0) & (V_cnt <= (I_v_sync - 1'b1)));

  // Delay line: the color takes a few clocks to compute, so HS/VS/DE are
  // delayed to stay lined up with it.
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
  // PART 2: visible-pixel position (x, y)
  assign De_pos = !Pout_de_dn[1] & Pout_de_dn[0];
  assign De_neg = Pout_de_dn[1] && !Pout_de_dn[0];
  assign Vs_pos = !Pout_vs_dn[1] && Pout_vs_dn[0];

  // x: restart at 0 when DE rises, count while DE is high
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) De_hcnt <= 12'd0;
    else if (De_pos == 1'b1) De_hcnt <= 12'd0;
    else if (Pout_de_dn[1] == 1'b1) De_hcnt <= De_hcnt + 1'b1;
    else De_hcnt <= De_hcnt;
  end

  // y: restart at 0 on a new frame, add 1 at the end of each visible line
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) De_vcnt <= 12'd0;
    else if (Vs_pos == 1'b1) De_vcnt <= 12'd0;
    else if (De_neg == 1'b1) De_vcnt <= De_vcnt + 1'b1;
    else De_vcnt <= De_vcnt;
  end

  //====================================================
  // PART 3: the grid
  // Vertical line every 80 pixels (plus the right edge)
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) Net_h_trig <= 1'b0;
    else if (((De_hcnt % 80 == 12'd0) || (De_hcnt == (I_h_res - 1'b1))) && (Pout_de_dn[1] == 1'b1))
      Net_h_trig <= 1'b1;
    else Net_h_trig <= 1'b0;
  end

  // Horizontal line every 45 pixels (plus the bottom edge)
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) Net_v_trig <= 1'b0;
    else if (((De_vcnt % 45 == 12'd0) || (De_vcnt == (I_v_res - 1'b1))) && (Pout_de_dn[1] == 1'b1))
      Net_v_trig <= 1'b1;
    else Net_v_trig <= 1'b0;
  end

  assign Net_pos = {Net_v_trig, Net_h_trig};

  // Pick the color: cell interior (00) or a line (anything else)
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) Net_grid <= 24'd0;
    else if (Pout_de_dn[2] == 1'b1)
      case (Net_pos)
        2'b00:   Net_grid <= (colour_pixel((De_hcnt - 1), De_vcnt) == 1'b0) ? BLACK : WHITE;
        2'b01:   Net_grid <= RED;  // on a vertical line
        2'b10:   Net_grid <= RED;  // on a horizontal line
        2'b11:   Net_grid <= RED;  // on both
        default: Net_grid <= BLACK;
      endcase
    else Net_grid <= BLACK;  // outside the visible area
  end
  // UPDATE logic
  integer sum = 0;
  reg [26:0] clk_count = 27'd0;
  integer x_pos, y_pos;
  reg [3:0] xm, xp, ym, yp;
  reg finished = 1'b0;
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) begin
      clk_count <= 27'd0;
      for (x_pos = 0; x_pos < 16; x_pos = x_pos + 1)
      for (y_pos = 0; y_pos < 16; y_pos = y_pos + 1)
      grid[x_pos][y_pos] <= (((x_pos * 5 + y_pos * 11) % 7) < 3);
    end else begin
      clk_count <= clk_count + 27'd1;
      if (clk_count == 27'd74_249_999) begin
        for (x_pos = 0; x_pos < 16; x_pos = x_pos + 1) begin
          for (y_pos = 0; y_pos < 16; y_pos = y_pos + 1) begin
            xm = x_pos - 4'd1;
            xp = x_pos + 4'd1;
            ym = y_pos - 4'd1;
            yp = y_pos + 4'd1;
            sum = grid[xm][ym] + grid[xm][y_pos] + grid[xm][yp] + grid[x_pos][ym] + grid[x_pos][yp] + grid[xp][ym] + grid[xp][y_pos] + grid[xp][yp];
            if (grid[x_pos][y_pos] == 1) grid[x_pos][y_pos] <= (sum == 2 || sum == 3) ? 1 : 0;
            else grid[x_pos][y_pos] <= (sum == 3) ? 1 : 0;
          end
        end
        clk_count <= 27'd0;
      end
    end
  end
  //====================================================
  // PART 4: output register
  always @(posedge I_pxl_clk or negedge I_rst_n) begin
    if (!I_rst_n) Data_tmp <= 24'd0;
    else Data_tmp <= Net_grid;
  end

  assign O_data_r = Data_tmp[7:0];
  assign O_data_g = Data_tmp[15:8];
  assign O_data_b = Data_tmp[23:16];

endmodule

