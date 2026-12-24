// "Stripes" by Uri Shaked (Apache-2.0), an example of the Tiny Tapeout VGA Playground, on softfpga.
// Set the clock to 25 MHz, press Run, open the VGA tab.
// top connects the Tiny Tapeout pins of the example to the pins of the softfpga board.
module top (
  input  wire       clk,
  output wire       hsync, vsync,
  output wire [1:0] r, g, b
);
  // reset for the first 15 clocks after power-up
  reg [3:0] por = 0;
  wire rst_n = &por;
  always @(posedge clk) if (!rst_n) por <= por + 1;

  wire [7:0] uo, uio_out, uio_oe;
  tt_um_vga_example demo (
    .ui_in(8'b0), .uo_out(uo), .uio_in(8'b0), .uio_out(uio_out), .uio_oe(uio_oe),
    .ena(1'b1), .clk(clk), .rst_n(rst_n)
  );

  // Tiny VGA order: {hsync, B0, G0, R0, vsync, B1, G1, R1}
  assign hsync = uo[7];
  assign vsync = uo[3];
  assign r = {uo[0], uo[4]};
  assign g = {uo[1], uo[5]};
  assign b = {uo[2], uo[6]};
endmodule

/*
 * Copyright (c) 2024 Uri Shaked
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_vga_example(
  input  wire [7:0] ui_in,    // Dedicated inputs
  output wire [7:0] uo_out,   // Dedicated outputs
  input  wire [7:0] uio_in,   // IOs: Input path
  output wire [7:0] uio_out,  // IOs: Output path
  output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
  input  wire       ena,      // always 1 when the design is powered, so you can ignore it
  input  wire       clk,      // clock
  input  wire       rst_n     // reset_n - low to reset
);

  // VGA signals
  wire hsync;
  wire vsync;
  wire [1:0] R;
  wire [1:0] G;
  wire [1:0] B;
  wire video_active;
  wire [9:0] pix_x;
  wire [9:0] pix_y;

  // TinyVGA PMOD
  assign uo_out = {hsync, B[0], G[0], R[0], vsync, B[1], G[1], R[1]};

  // Unused outputs assigned to 0.
  assign uio_out = 0;
  assign uio_oe  = 0;

  // Suppress unused signals warning
  wire _unused_ok = &{ena, ui_in, uio_in};

  reg [9:0] counter;

  hvsync_generator hvsync_gen(
    .clk(clk),
    .reset(~rst_n),
    .hsync(hsync),
    .vsync(vsync),
    .display_on(video_active),
    .hpos(pix_x),
    .vpos(pix_y)
  );
  
  wire [9:0] moving_x = pix_x + counter;

  assign R = video_active ? {moving_x[5], pix_y[2]} : 2'b00;
  assign G = video_active ? {moving_x[6], pix_y[2]} : 2'b00;
  assign B = video_active ? {moving_x[7], pix_y[5]} : 2'b00;
  
  // Changed for softfpga: the original counts with "posedge vsync" as a second clock.
  // Here everything runs on clk and the rising edge of vsync is detected instead.
  reg vsync_old;
  always @(posedge clk) begin
    vsync_old <= vsync;
    if (~rst_n)
      counter <= 0;
    else if (vsync && !vsync_old)
      counter <= counter + 1;
  end

  // Suppress unused signals warning
  wire _unused_ok_ = &{moving_x, pix_y};

endmodule

// VGA timing for 640 x 480, written for the softfpga examples (MIT license).
// It has the ports that Tiny Tapeout VGA designs expect from their "hvsync_generator".
//   a line:  640 visible + 16 front porch + 96 sync + 48 back porch = 800 clocks
//   a frame: 480 visible + 10 front porch +  2 sync + 33 back porch = 525 lines
module hvsync_generator (
  input  wire       clk,
  input  wire       reset,
  output reg        hsync, vsync,      // 0 during the sync pulse
  output wire       display_on,        // 1 in the visible part
  output reg  [9:0] hpos, vpos
);
  wire line_end  = (hpos == 10'd799);
  wire frame_end = (vpos == 10'd524);

  always @(posedge clk)
    if (reset) begin
      hpos <= 10'd0;
      vpos <= 10'd0;
    end else if (line_end) begin
      hpos <= 10'd0;
      vpos <= frame_end ? 10'd0 : vpos + 10'd1;
    end else
      hpos <= hpos + 10'd1;

  always @(posedge clk) begin
    hsync <= (hpos < 10'd656) || (hpos >= 10'd752);
    vsync <= (vpos < 10'd490) || (vpos >= 10'd492);
  end

  assign display_on = (hpos < 10'd640) && (vpos < 10'd480);
endmodule
