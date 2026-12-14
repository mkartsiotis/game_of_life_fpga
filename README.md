```markdown
# FPGA Game of Life (720p HDMI Demo)

A hardware implementation of Conway's Game of Life in Verilog on the Sipeed Tang Nano 20K (Gowin GW2AR-18C) with direct 720p60 HDMI output. This is a "Hello World" FPGA demo project built to practice video timing, multi-stage pixel pipelines, parallel grid updates, and self-checking simulation.

## Demo Video

> **[Demo Video: `docs/demo.mp4`]** (Replace this link with your recording or GIF showing reset, intermediate generations, and the final stable blocks)

## Architecture Diagram

```text
27 MHz Crystal
      |
      v
[ TMDS_rPLL ] ---> 371.25 MHz (serial_clk) ------------------------+
      |                                                            |
      v                                                            |
[ CLKDIV /5 ] ---> 74.25 MHz (pix_clk)                             |
      |                                                            v
      +---> [ testpattern.v ]                               [ DVI_TX_Top ]
                 |                                                 |
                 +---> [ Frame Counters ] ---> raw DE, HS, VS      |
                 |            |                     |              |
                 |            v                     v              |
                 |     [ Stage 0..1 ]        [ 5-Bit Delay Line ]  |
                 |     De_hcnt, De_vcnt      Pout_*_dn[4:0]        |
                 |     cell_x, cell_y               |              |
                 |            |                     |              |
                 |            v                     |              |
                 |     [ Stage 2: Grid Lookup ] <---+-- [ 16x16 Grid & 1 Hz Update ]
                 |            |                     |   (8-neighbor parallel update)
                 |            v                     |              |
                 |     [ Stage 3: Color Mux ]       |              |
                 |            |                     |              |
                 |            v                     v              |
                 +---> [ Stage 4: Output Reg ] ---> O_data_r/g/b   |
                                                    O_de/O_hs/O_vs +---> HDMI Pins (1280x720)

```

## Following the Diagram

1. **Clock Generation (`video_top.v`):** The 27 MHz crystal feeds `TMDS_rPLL` to generate the 371.25 MHz `serial_clk`. `CLKDIV` divides `serial_clk` by 5 to create the 74.25 MHz `pix_clk` required for 1280x720 video at 60 Hz.
2. **Frame Counters (`testpattern.v`, Part 1):** `H_cnt` (0 to 1649) and `V_cnt` (0 to 749) count every pixel and line across the full frame, including sync and blanking intervals, to produce raw `DE`, `HS`, and `VS` signals.
3. **5-Bit Delay Line:** Computing pixel coordinates and cell colors takes several clock cycles. `DE`, `HS`, and `VS` pass through a 5-stage shift register (`Pout_*_dn[4:0]`) so sync signals reach `DVI_TX_Top` on the exact same cycle as the pixel color.
4. **Pixel and Cell Counters (Stages 0 and 1):** When `DE` rises, `De_hcnt` (0 to 1279) and `De_vcnt` (0 to 719) track visible screen coordinates. Sub-pixel counters (`sub_x` from 0 to 79, `sub_y` from 0 to 44) advance the 16x16 cell indices (`cell_x`, `cell_y`).
5. **16x16 Grid Update (Part 4):** Every 74,250,000 cycles (1 second), all 256 cells in `grid` read their 8 neighbors and update together on a single clock edge.
6. **Color Selection and Output (Stages 2 to 4):** Stage 2 reads `grid[cell_x][cell_y]` and checks whether the pixel sits on a grid border. Stage 3 picks red for grid lines, white for a live cell, or black for a dead cell. Stage 4 registers the 24-bit color alongside `O_de`, `O_hs`, and `O_vs` into `DVI_TX_Top`, which serializes the TMDS signals to the HDMI pins.

## Design Decisions

* **No Framebuffer:** Storing a full 1280x720 RGB image takes over 22 Mbits of memory. Instead, `testpattern.v` stores only 256 bits in `grid` and computes each pixel color on the fly from `(De_hcnt, De_vcnt)`.
* **Counters Instead of Dividers:** Dividing `De_hcnt / 80` and `De_vcnt / 45` combinationally builds slow 12-bit divider circuits inside a 13.47 ns clock period. Resetting `sub_x` at 79 and `sub_y` at 44 tracks `cell_x` and `cell_y` with simple comparators and adders.
* **4-Bit Unsigned Torus Wrapping:** Neighbor indices (`xm`, `xp`, `ym`, `yp`) are 4-bit unsigned registers (`[3:0]`). Subtracting 1 from 0 wraps to 15, and adding 1 to 15 wraps to 0. This connects opposite edges of the 16x16 grid into a torus without boundary multiplexers.
* **Parallel Update with Nonblocking Assignments:** Inside the 1-second update block, `grid` updates with nonblocking assignments (`<=`) so all 256 cells evaluate the previous generation at the same time. Helper indices (`xm`, `xp`, `ym`, `yp`) use blocking assignments (`=`) so each loop iteration computes its own neighbors immediately.
* **Symmetric Seed for Hardware Verification:** Resetting `grid` with `((x * 5 + y * 11) % 7) < 3` starts from a rotationally symmetric state that settles into five 2x2 still-life blocks, including one split across the four screen corners. Seeing all five blocks confirms both the Game of Life rules and toroidal edge wrapping.
* **Parameterized Simulation Speed:** `GEN_TICKS` defaults to `74_249_999` (1 second) on hardware and overrides to 2 frames in `tb_testpattern.v`, letting Icarus Verilog verify multi-generation updates and `O_de` alignment in seconds.

## Problems Solved During Development

* **Blocking vs. Nonblocking Helper Indices:** Using `<=` for `xm`, `xp`, `ym`, and `yp` inside the `for` loops turned them into flip-flops holding stale values until the end of the clock edge. Switching those scratch variables to `=` fixed neighbor lookups across all 256 cells.
* **32-Bit Index Overflow:** Writing `grid[x - 1]` evaluated `x - 1` as a 32-bit signed integer (`-1` at `x = 0`), causing out-of-range reads. Computing `xm = x[3:0] - 4'd1` in 4 bits forced clean wraparound between 0 and 15.
* **Immediate Extinction on Simple Seeds:** A checkerboard and a `mod 3` pattern both died out across the entire torus within 1 to 2 seconds, leaving a blank screen before the monitor locked onto HDMI. Switching to a `mod 7` initial pattern kept active generations visible long enough to verify the rules.

## Project Structure & Simulation

```text
game_of_life_fpga/
├── game_of_life.gprj          # Gowin EDA project file (GW2AR-18C)
├── rtl/
│   ├── video_top.v            # Top-level PLL, clock divider, and DVI wrapper
│   ├── testpattern.v          # 720p timing, 5-stage pipeline, and Game of Life engine
│   └── key_led_ctrl.v         # Debounced button and onboard LED status controller
├── ip/                        # Gowin IP cores (dvi_tx, gowin_rpll)
├── constraints/               # Pinout (.cst) and 74.25 MHz clock constraints (.sdc)
├── sim/
│   ├── tb_testpattern.v       # Self-checking testbench for border alignment and rules
│   └── run_sim.sh             # Icarus Verilog build and run script
└── docs/                      # Demo video and waveform captures

```

Run the simulation:

```bash
./sim/run_sim.sh

```

## Next Step: FPGA Partial Differential Equation Solver

This demo is the first step toward building a Partial Differential Equation (PDE) solver on the FPGA for heat transfer and electromagnetic field problems. Both designs share the same hardware structure: a 2D spatial grid where each node updates iteratively from its neighbors under fixed initial and boundary conditions. The next version will replace the 1-bit cell state in `grid` with fixed-point field values and arithmetic stencil updates mapped to FPGA DSP multipliers and Block RAM.

```

```
