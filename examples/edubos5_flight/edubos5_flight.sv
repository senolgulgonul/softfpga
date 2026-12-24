// eduBOS5, HDMI lab 7: Flight on click. A small game without a CPU, here on the VGA monitor.
// From https://github.com/chili-chips/eduBOS5 (1.labs/02.HDMI123/LAB_7)
// Copyright (c) 2022-2026 Chili.CHIPS, SPDX-License-Identifier: BSD-3-Clause (see LICENSE.txt)
//
// softfpga board, 1 MHz clock. Press Run, open the VGA tab and play with the keyboard:
//   arrow up   fly up (the ball falls by itself)       r   start again
// Fly the ball through the gap of the pipe. Red means that you hit it. The LEDs are the wings.
// A hint: press once when the pipe is halfway between the right edge and the ball.
//
// Changed for softfpga: the lab sends its picture to HDMI. Its hdmi_backend is replaced by one
// that drives VGA pins, hdmi_pkg got the 640 x 480 mode, and "board" connects pins and keys.
// The game computes in 640 x 480, and every 4th pixel of every 4th line goes to the monitor:
// 160 x 120, so a frame takes 25 000 clocks and not 420 000: 40 frames per second at 1 MHz.
// The game itself is the module "top" at the end. Three of its numbers are changed, because the
// lab is made for a screen of 720 lines: a smaller ball, a slower pipe and a higher jump.

// ──── hdmi_pkg.sv ────
// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   HDMI (DVI) video: the video modes, the pixel and the TMDS types.
//
//   The video mode is a parameter (MODE) of every lab's top. All modes are
//   60 Hz, progressive, 24-bit RGB. Pixel clock: what the standard asks /
//   what the Tang Nano 20K makes from its 27 MHz (fpga_hdmi_pll):
//
//   MODE               active     total      H fp/sync/bp pol  V fp/sync/bp pol  pixel clock MHz
//   MODE_1280X720_CEA  1280x720   1650x750   110/40/220  +     5/5/20  +         74.25  / 74.25
//   MODE_1280X720_RB2  1280x720   1360x741     8/32/40   +     7/8/6   -         60.466 / 60.48
//   MODE_1024X768_RB2  1024x768   1104x790     8/32/40   +     8/8/6   -         52.330 / 52.20
//   MODE_800X600_RB2    800x600    880x618     8/32/40   +     4/8/6   -         32.630 / 32.40
//   MODE_1280X960_RB2  1280x960   1360x988     8/32/40   +    14/8/6   -         80.621 / 81.00
//
//   CEA: CEA-861 VIC 4, the same as VESA DMT 1280x720: TVs and monitors
//   take it. RB2: VESA CVT with reduced blanking, version 2: a short
//   blanking (H: 80 pixels; V: at least 460 us), so the same picture needs a lower
//   pixel clock (720p: 60.5 MHz, not 74.25). PC monitors take it; many
//   TVs do not. Where the 27 MHz PLL cannot hit the clock, the refresh
//   rate moves a little (59.6 to 60.3 Hz): monitors accept that.
//
//   The serial (TMDS) clock is 5x the pixel clock (10 bits per pixel, on
//   both edges): 162 to 405 MHz here, inside the GW2AR-18's PLL output
//   range (up to 625 MHz). 1920x1080 at 60 Hz would need 742.5 MHz: out
//   of reach, so it is not a mode.
//==========================================================================

package hdmi_pkg;

  //--------------------------------------
  // The video modes and their timing
  //--------------------------------------
  typedef enum logic [2:0] {
    MODE_1280X720_CEA = 3'd0,
    MODE_1280X720_RB2 = 3'd1,
    MODE_1024X768_RB2 = 3'd2,
    MODE_800X600_RB2  = 3'd3,
    MODE_1280X960_RB2 = 3'd4,
    MODE_640X480_VGA  = 3'd5   // softfpga: added
  } video_mode_e;

  typedef logic [11:0] pos_t;  // a screen position or a count of pixels or lines

  // one direction (H or V) of a mode, in pixels (H) or lines (V)
  typedef struct packed {
    pos_t active;  // [48:37] visible
    pos_t front;   // [36:25] front porch: from the end of the visible part to the sync
    pos_t sync;    // [24:13] sync pulse
    pos_t total;   // [12:1] the whole line or frame: active + front + sync + back porch
    logic pol;     // [0]    sync polarity: 1 high while in sync, 0 low
  } vtiming_t;

  typedef struct packed {
    vtiming_t    h;        // [115:67]
    vtiming_t    v;        // [66:18]
    logic [17:0] pix_khz;  // [17:0]  the pixel clock the standard asks, kHz
  } vmode_t;

  // one direction of a mode, from its numbers
  function automatic vtiming_t vt(pos_t active, pos_t front, pos_t sync, pos_t total, logic pol);
    vtiming_t t;
    t.active = active;
    t.front  = front;
    t.sync   = sync;
    t.total  = total;
    t.pol    = pol;
    return t;
  endfunction : vt

  // the timing of a mode: vt(active, front porch, sync, total, sync polarity)
  function automatic vmode_t vmode(video_mode_e m);
    vmode_t t;
    unique case (m)
      MODE_1280X720_CEA: begin
        t.h       = vt(12'd1280, 12'd110, 12'd40, 12'd1650, 1'b1);
        t.v       = vt(12'd720, 12'd5, 12'd5, 12'd750, 1'b1);
        t.pix_khz = 18'd74_250;
      end
      MODE_1280X720_RB2: begin
        t.h       = vt(12'd1280, 12'd8, 12'd32, 12'd1360, 1'b1);
        t.v       = vt(12'd720, 12'd7, 12'd8, 12'd741, 1'b0);
        t.pix_khz = 18'd60_466;
      end
      MODE_1024X768_RB2: begin
        t.h       = vt(12'd1024, 12'd8, 12'd32, 12'd1104, 1'b1);
        t.v       = vt(12'd768, 12'd8, 12'd8, 12'd790, 1'b0);
        t.pix_khz = 18'd52_330;
      end
      MODE_800X600_RB2: begin
        t.h       = vt(12'd800, 12'd8, 12'd32, 12'd880, 1'b1);
        t.v       = vt(12'd600, 12'd4, 12'd8, 12'd618, 1'b0);
        t.pix_khz = 18'd32_630;
      end
      MODE_1280X960_RB2: begin
        t.h       = vt(12'd1280, 12'd8, 12'd32, 12'd1360, 1'b1);
        t.v       = vt(12'd960, 12'd14, 12'd8, 12'd988, 1'b0);
        t.pix_khz = 18'd80_621;
      end
      MODE_640X480_VGA: begin  // softfpga: added
        t.h       = vt(12'd640, 12'd16, 12'd96, 12'd800, 1'b0);
        t.v       = vt(12'd480, 12'd10, 12'd2, 12'd525, 1'b0);
        t.pix_khz = 18'd25_175;
      end
      default: begin
        t = '0;
      end
    endcase
    return t;
  endfunction : vmode

  //--------------------------------------
  // Pixel and TMDS
  //--------------------------------------
  typedef logic [7:0] color_t;

  typedef struct packed {
    color_t r;  // [23:16] TMDS channel 2
    color_t g;  // [15:8] TMDS channel 1
    color_t b;  // [7:0]  TMDS channel 0, which also carries HSYNC and VSYNC
  } pix_t;

  typedef logic [9:0] tmds_t;  // one TMDS symbol, bit 0 is sent first

endpackage : hdmi_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------

module board (
  input  logic       clk,            // 1 MHz
  input  logic       rx,             // keyboard, 9600 baud
  output logic       hsync, vsync,
  output logic [1:0] r, g, b,
  output logic [5:0] led
);
  // keyboard receiver: a byte is ready when its stop bit has come
  localparam int BIT = 1_000_000 / 9_600;
  logic       busy = 0;
  logic [7:0] clocks = '0;
  logic [3:0] bitno = '0;
  logic [7:0] key = '0;
  logic       ready = 0;
  always_ff @(posedge clk) begin
    ready <= 0;
    if (!busy) begin
      clocks <= '0;
      bitno  <= '0;
      busy   <= !rx;
    end else begin
      if (clocks == BIT / 2) begin
        if (bitno >= 1 && bitno <= 8) key <= {rx, key[7:1]};
        if (bitno == 9) begin ready <= 1; busy <= 0; end
      end
      if (clocks == BIT - 1) begin clocks <= '0; bitno <= bitno + 1'b1; end
      else clocks <= clocks + 1'b1;
    end
  end

  // a key works like a short press of a button: a little longer than one frame
  logic [14:0] hold = '0;
  logic [1:0]  btn = '0;             // [0] S1: start again   [1] S2: fly up
  always_ff @(posedge clk)
    if (ready && (key == "A" || key == "r")) begin       // arrow up is ESC [ A
      btn  <= (key == "r") ? 2'b01 : 2'b10;
      hold <= 15'd27_000;
    end else if (hold != 0) hold <= hold - 1'b1;
    else btn <= '0;

  // the lab's HDMI pins carry the VGA signals (see hdmi_backend)
  logic [5:0] led_n;
  assign led = ~led_n;
  top #(.MODE(hdmi_pkg::MODE_640X480_VGA)) game (
    .clk_27(clk), .btn(btn), .led_n(led_n),
    .hdmi_clk_p(hsync), .hdmi_clk_n(vsync),
    .hdmi_dat_p({r[1], g[1], b[1]}), .hdmi_dat_n({r[0], g[0], b[0]})
  );
endmodule

// In place of the lab's HDMI back end: the same ports, but VGA signals on the outputs, two bits
// per color. It counts 160 x 120 pixels (200 x 125 with the pauses) and gives x and y times 4.
module hdmi_backend
  import hdmi_pkg::*;
#(
  parameter video_mode_e MODE = MODE_640X480_VGA
) (
  input  logic       clk_27,
  output logic       clk_pix, srst_n,
  output pos_t       x, y,
  input  pix_t       pix,
  output logic       frame_done,
  output logic       hdmi_clk_p,     // hsync
  output logic       hdmi_clk_n,     // vsync
  output logic [2:0] hdmi_dat_p,     // red, green, blue: the high bits
  output logic [2:0] hdmi_dat_n      // and the low bits
);
  logic [1:0] ok = '0;               // a short reset after power-up
  assign clk_pix = clk_27;
  assign srst_n  = ok[1];
  always_ff @(posedge clk_pix) ok <= {ok[0], 1'b1};

  logic [7:0] col;                   // 0-159 visible, up to 199
  logic [6:0] row;                   // 0-119 visible, up to 124
  assign x = {2'b00, col, 2'b00};
  assign y = {3'b000, row, 2'b00};

  always_ff @(posedge clk_pix)
    if (!srst_n) begin
      col <= '0;
      row <= '0;
      frame_done <= 0;
      {hdmi_clk_p, hdmi_clk_n} <= 2'b11;
      {hdmi_dat_p, hdmi_dat_n} <= '0;
    end else begin
      col <= (col == 199) ? '0 : col + 1'b1;
      if (col == 199) row <= (row == 124) ? '0 : row + 1'b1;
      frame_done <= (col == 0) && (row == 120);
      hdmi_clk_p <= !(col >= 168 && col < 184);
      hdmi_clk_n <= !(row >= 121 && row < 123);
      if (col < 160 && row < 120) begin
        hdmi_dat_p <= {pix.r[7], pix.g[7], pix.b[7]};
        hdmi_dat_n <= {pix.r[6], pix.g[6], pix.b[6]};
      end else
        {hdmi_dat_p, hdmi_dat_n} <= '0;
    end
endmodule

// ──── top.sv ────
// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   HDMI lab 7, game step 6: flight on click. The swallow beats its wings
//   (the six LEDs) once each time S2 is pressed: 8 phases, WING_FRAMES
//   frames each, then the LEDs rest until the next press.
//    - S1: start again
//    - S2: fly up
//    - LED0..LED5: the wings
//==========================================================================

module top
  import hdmi_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2  // hdmi_pkg: the video modes
) (
    input  logic       clk_27,      // 27 MHz oscillator
    input  logic [1:0] btn,         // S1 (btn[0]), S2 (btn[1]): 1 while pressed
    output logic [5:0] led_n,       // LED0..LED5: 0 lights

    output logic       hdmi_clk_p,  // HDMI connector
    output logic       hdmi_clk_n,
    output logic [2:0] hdmi_dat_p,
    output logic [2:0] hdmi_dat_n
);

  localparam vmode_t T = vmode(MODE);
  localparam int HA = int'(T.h.active);  // screen width
  localparam int VA = int'(T.v.active);  // screen height

  // the ball: its centre is at BALL_X, ball_y
  localparam int BALL_X = HA / 2;
  localparam int BALL_R = 30;  // radius (softfpga: was 50)
  localparam int TOP = 60;  // the highest ball_y
  localparam int GROUND = VA - 60;  // the lowest ball_y
  localparam int BALL_STEP = 3;  // speed: pixels per frame
  localparam int JUMP = 130;  // (softfpga: was 100) S2 lifts the ball this far above where it is

  // the pipe: PIPE_W wide, its left edge at pipe_x; the ball passes through
  // its gap, from GAP_TOP down to GAP_BOT
  localparam int PIPE_W = 40;
  localparam int PIPE_STEP = 4;  // speed: pixels per frame (softfpga: was 6)
  localparam int GAP_TOP = VA - 270;
  localparam int GAP_BOT = VA - 100;

  // the wings on the LEDs
  localparam int WING_FRAMES = 4;  // frames per wing phase: a beat in half a second

  // the 8 phases of a wing beat, LED5..LED0, 0 lights
  function automatic logic [5:0] wings_n(logic [2:0] phase);
    unique case (phase)
      3'd0: begin
        return 6'b111111;
      end
      3'd1: begin
        return 6'b110011;
      end
      3'd2: begin
        return 6'b100001;
      end
      3'd3, 3'd4: begin
        return 6'b000000;
      end
      3'd5: begin
        return 6'b001100;
      end
      3'd6: begin
        return 6'b011110;
      end
      3'd7: begin
        return 6'b111111;
      end
      default: begin
        return 6'b111111;
      end
    endcase
  endfunction : wings_n

  localparam pix_t BALL_COLOR = 24'hFF_D1_28;  // yellow
  localparam pix_t PIPE_COLOR = 24'h00_A4_00;  // green
  localparam pix_t SKY_COLOR  = 24'h21_21_21;  // dark grey
  localparam pix_t OVER_COLOR = 24'hC0_00_00;  // red: game over

  typedef logic signed [12:0] spos_t;  // a signed screen position

  logic clk_pix;
  logic srst_n;
  pos_t x;
  pos_t y;
  pix_t pix;
  logic frame_done;

  hdmi_backend #(
      .MODE (MODE)
  ) u_hdmi (
      .clk_27     (clk_27),
      .clk_pix    (clk_pix),
      .srst_n     (srst_n),
      .x          (x),
      .y          (y),
      .pix        (pix),
      .frame_done (frame_done),
      .hdmi_clk_p (hdmi_clk_p),
      .hdmi_clk_n (hdmi_clk_n),
      .hdmi_dat_p (hdmi_dat_p),
      .hdmi_dat_n (hdmi_dat_n)
  );

  // the buttons, synchronized to clk_pix
  logic [1:0] btn_meta;
  logic [1:0] btn_sync;

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      btn_meta <= '0;
      btn_sync <= '0;
    end
    else begin
      btn_meta <= btn;
      btn_sync <= btn_meta;
    end
  end

  //--------------------------------------
  // The game: moves once per frame
  //--------------------------------------
  pos_t  ball_y;
  pos_t  ball_top;  // the ball rises to here, then falls
  logic  falling;  // 1: the ball falls, 0: it rises
  spos_t pipe_x;  // its left edge: off the screen to the left when negative
  logic  game_over;
  logic  hit;  // the ball's box overlaps the pipe

  assign hit = (pipe_x <= spos_t'(BALL_X + BALL_R))
             & (pipe_x + spos_t'(PIPE_W) > spos_t'(BALL_X - BALL_R))
             & ((ball_y < pos_t'(GAP_TOP + BALL_R)) | (ball_y + pos_t'(BALL_R) >= pos_t'(GAP_BOT)));

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      ball_y    <= pos_t'(GROUND);
      ball_top  <= pos_t'(GROUND);
      falling   <= 1'b1;
      pipe_x    <= spos_t'(HA);
      game_over <= 1'b0;
    end
    else if (btn_sync[0] == 1'b1) begin  // S1: start again
      ball_y    <= pos_t'(GROUND);
      ball_top  <= pos_t'(GROUND);
      falling   <= 1'b1;
      pipe_x    <= spos_t'(HA);
      game_over <= 1'b0;
    end
    else if ((frame_done == 1'b1) && (game_over == 1'b0)) begin
      if (hit == 1'b1) begin
        game_over <= 1'b1;
      end

      // the pipe moves left; once it is off the screen, it starts again at the right
      if (pipe_x <= spos_t'(PIPE_STEP - PIPE_W)) begin
        pipe_x <= spos_t'(HA);
      end
      else begin
        pipe_x <= pipe_x - spos_t'(PIPE_STEP);
      end

      if ((falling == 1'b0) && (ball_y > ball_top)) begin  // rise
        ball_y <= ball_y - pos_t'(BALL_STEP);
      end
      else if (((falling == 1'b1) || (btn_sync[1] == 1'b0)) && (ball_y < pos_t'(GROUND))) begin
        // fall, down to the ground; not while S2 holds the ball up
        ball_y  <= ball_y + pos_t'(BALL_STEP);
        falling <= 1'b1;
      end

      // S2: fly up, JUMP pixels above where the ball is now (not above TOP)
      if (btn_sync[1] == 1'b1) begin
        falling <= 1'b0;
        if (ball_y > pos_t'(TOP + JUMP)) begin
          ball_top <= ball_y - pos_t'(JUMP);
        end
        else begin
          ball_top <= pos_t'(TOP);
        end
      end
    end
  end

  // the wings: a press of S2 (its rising edge) starts a beat, if none is
  // on; the next phase every WING_FRAMES frames
  logic [3:0] wing_frames;
  logic [2:0] wing_phase;
  logic       beating;
  logic       s2_q;  // S2 at the last frame_done

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      wing_frames <= '0;
      wing_phase  <= '0;
      beating     <= 1'b0;
      s2_q        <= 1'b0;
      led_n       <= '1;
    end
    else begin
      // S2 sampled once per frame: its bounces (a few ms) cannot start a beat
      if (frame_done == 1'b1) begin
        s2_q <= btn_sync[1];
      end
      if ((frame_done == 1'b1) && (btn_sync[1] == 1'b1) && (s2_q == 1'b0)
          && (beating == 1'b0)) begin  // a press, and no beat on
        beating     <= 1'b1;
        wing_frames <= '0;
        wing_phase  <= '0;
      end
      else if ((frame_done == 1'b1) && (beating == 1'b1)) begin
        if (wing_frames == 4'(WING_FRAMES - 1)) begin
          wing_frames <= '0;
          wing_phase  <= wing_phase + 1'b1;
          if (wing_phase == 3'd7) begin
            beating <= 1'b0;
          end
        end
        else begin
          wing_frames <= wing_frames + 1'b1;
        end
      end

      if ((game_over == 1'b1) || (beating == 1'b0)) begin
        led_n <= '1;
      end
      else begin
        led_n <= wings_n(wing_phase);
      end
    end
  end

  //--------------------------------------
  // Paint: the ball is the pixels with dx^2 + dy^2 <= BALL_R^2. Only
  // inside its square (|dx|, |dy| <= BALL_R) are the squares worked out:
  // small numbers, small multipliers
  //--------------------------------------
  spos_t              dx;  // from the ball's centre
  spos_t              dy;
  logic signed [ 6:0] dxs;  // dx, dy inside the ball's square: -64..63
  logic signed [ 6:0] dys;
  logic signed [13:0] dx2;
  logic signed [13:0] dy2;
  logic               in_ball;
  logic               in_pipe;

  always_comb begin
    dx = spos_t'(x) - spos_t'(BALL_X);
    dy = spos_t'(y) - spos_t'(ball_y);
    dxs = dx[6:0];
    dys = dy[6:0];
    dx2 = 14'(dxs) * 14'(dxs);
    dy2 = 14'(dys) * 14'(dys);
    in_ball = (dx >= -spos_t'(BALL_R))
            & (dx <= spos_t'(BALL_R))
            & (dy >= -spos_t'(BALL_R))
            & (dy <= spos_t'(BALL_R))
            & (dx2 + dy2 <= 14'(BALL_R * BALL_R));
    in_pipe = (spos_t'(x) >= pipe_x)
            & (spos_t'(x) < pipe_x + spos_t'(PIPE_W))
            & ((y < pos_t'(GAP_TOP)) | (y >= pos_t'(GAP_BOT)));

    if (game_over == 1'b1) begin
      pix = OVER_COLOR;
    end
    else if (in_pipe == 1'b1) begin
      pix = PIPE_COLOR;
    end
    else if (in_ball == 1'b1) begin
      pix = BALL_COLOR;
    end
    else begin
      pix = SKY_COLOR;
    end
  end

endmodule : top

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
