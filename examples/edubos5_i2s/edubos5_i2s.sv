// eduBOS5, lab 14: I2S master. A note over I2S, on the speaker of the softfpga board.
// From https://github.com/chili-chips/eduBOS5 (1.labs/14.I2S_master)
// Copyright (c) 2026 Chili.CHIPS, SPDX-License-Identifier: BSD-3-Clause (see LICENSE.txt)
//
// softfpga board, 1 MHz clock. Press Run and listen; the Sound tab shows the wave.
//   sw0 (S1)  the next note, C4 to C5       sw1 (S2)  louder, 4 steps
// A switch works like the lab's button: turn it on (pressed) and off again (released).
//
// Changed for softfpga: 1 MHz instead of 108 MHz, so 7812 samples per second instead of 48 214
// (two numbers in lab_14_pkg), a simple model in place of the Gowin PLL, and the module "board",
// which connects the pins. The rest is the lab's own code.

// ──── lab_14_pkg.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 14, the I2S master: the numbers of the lab.
//
//   The sample rate comes from the 108 MHz clock by counting: a BCLK period
//   is 2 x BCLK_HALF clocks, a frame (one sample, left and right) is 32
//   BCLKs. 48 kHz would need BCLK_HALF = 35.156; it must be whole, so 35:
//
//     108 000 000 / (64 x 35) = 48 214.29 Hz, 0.45 % above 48 kHz
//
//   The tone source knows the true rate (rate_dhz), so its notes are in
//   tune all the same.
//==========================================================================

package lab_14_pkg;

  localparam int CLK_HZ  = 1_000_000;    // softfpga: was 108_000_000
  localparam int RATE_HZ = 7_812;        // softfpga: was 48_000

  // clocks in half a BCLK period, the nearest whole number: 35
  function automatic int bclk_half(int clk_hz, int rate_hz);
    return (clk_hz + 32 * rate_hz) / (64 * rate_hz);
  endfunction

  // the sample rate we get, in tenths of a Hz, rounded: 482 143
  function automatic int rate_dhz(int clk_hz, int half);
    return (10 * clk_hz + 32 * half) / (64 * half);
  endfunction

  localparam int I2S_HALF = bclk_half(CLK_HZ, RATE_HZ);  // 35

  // one sample: 16 bits, two's complement, left and right. Packed left first,
  // so bit 31 is the left word's MSB: the first bit of a frame on the wire
  typedef struct packed {
    logic [15:0] left;   // [31:16]
    logic [15:0] right;  // [15:0]
  } sample_t;

  // the notes S1 steps through: C major, C4 to C5, in tenths of a Hz
  typedef logic [2:0] note_t;

  function automatic int note_dhz(input note_t n);
    int f;
    unique case (n)
      3'd0:    f = 2616;  // C4 (261.63 Hz)
      3'd1:    f = 2937;  // D4
      3'd2:    f = 3296;  // E4
      3'd3:    f = 3492;  // F4
      3'd4:    f = 3920;  // G4
      3'd5:    f = 4400;  // A4, the tuning fork: 440 Hz
      3'd6:    f = 4939;  // B4
      default: f = 5233;  // C5
    endcase
    return f;
  endfunction

  // the loudness S2 steps through: each step doubles the swing (+6 dB)
  typedef logic [1:0] vol_t;
  localparam vol_t VOL_START = 2'd1;

  function automatic logic signed [15:0] amplitude(input vol_t v);
    return 16'sd1024 <<< v;  // 1024, 2048, 4096, 8192: 3 % to 25 % of full scale
  endfunction

endpackage : lab_14_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------

// ──── softfpga: in place of fpga_pll.sv, the clock as it comes and a short reset ────
module fpga_pll (
  input  logic clk_27,
  input  logic force_rst,
  output logic srst_n,
  output logic clk
);
  logic [1:0] ok = '0;
  assign clk    = clk_27;
  assign srst_n = ok[1];
  always_ff @(posedge clk) ok <= force_rst ? '0 : {ok[0], 1'b1};
endmodule

module board (
  input  logic       clk,            // 1 MHz
  input  logic [1:0] sw,
  output logic       bclk, lrck, din,
  output logic [5:0] led
);
  logic [5:0] led_n;
  logic       pa_en;                 // the amplifier is always on here
  assign led = ~led_n;
  lab_14 #(.TICK_CLKS(5_000)) lab (  // buttons: every 5 ms, as in the lab
    .clk_27(clk), .btn_s1(sw[0]), .btn_s2(sw[1]),
    .i2s_bclk(bclk), .i2s_lrck(lrck), .i2s_din(din), .pa_en(pa_en), .led_n(led_n)
  );
endmodule

// ──── debounce.sv ────
// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Debouncer of a push-button or switch: the output goes active after
//   three samples in a row see the input active, and inactive at the first
//   one that does not. A sample is taken at each tick: the caller picks the
//   rate, a few ms apart for a mechanical contact. The input must already be
//   synchronous to clk (a synchronizer before it).
//==========================================================================

module debounce #(
    parameter bit ACTIVE = 1'b1  // 1: the input is active high; 0: active low
) (
    input  logic arst_n,
    input  logic clk,
    input  logic tick,    // take a sample

    input  logic inp,
    output logic out      // 1 while the input is active, debounced
);

  logic [2:0] pipe;

  always_ff @(negedge arst_n or posedge clk) begin
    if (arst_n == 1'b0) begin
      pipe <= {3{~ACTIVE}};
      out  <= 1'b0;
    end
    else if (tick == 1'b1) begin
      pipe <= {pipe[1:0], inp};
      out  <= (pipe == {3{ACTIVE}});
    end
  end

endmodule : debounce

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------

// ──── button_press.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   One push button in, one clean pulse per press out. Three steps:
//
//     btn --> synchronizer --> debouncer --> edge detector --> press
//             two flops        debounce.sv   held -> once
//
//   - synchronizer: the pin changes whenever it likes, not on our clock.
//     The first flop may go metastable; the second gives it a clock to
//     settle.
//   - debouncer (2.rtl/1.lib/debounce.sv): a contact bounces for a few
//     ms. It samples the button at each tick (5 ms apart on the board) and
//     says "pressed" after three samples in a row, "released" at the
//     first one that is not. A bounce shorter than two ticks never gets
//     three samples.
//   - edge detector: "pressed now, not a clock ago" is one pulse. Hold
//     the button as long as you like: still one press.
//==========================================================================

module button_press #(
    // 1: the debouncer is in. 0: it is out, the synchronized pin goes
    // straight to the edge detector (challenge 2: watch the count go wrong).
    // Pros of 0: no delay (the debouncer adds 3 to 4 ticks). Cons: every
    // bounce is a press. Keep 1 on a real button.
    parameter bit DEBOUNCE = 1'b1
) (
    input  logic clk,
    input  logic srst_n,
    input  logic tick,    // sample the button now (debouncer)

    input  logic btn,     // the pin: 1 while pressed; asynchronous, bouncy
    output logic press    // one clock high per press
);

  //--------------------------------------
  // Synchronizer: two flops in a row
  //--------------------------------------
  logic btn_meta;  // may go metastable
  logic btn_sync;  // safe to use

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      btn_meta <= 1'b0;
      btn_sync <= 1'b0;
    end
    else begin
      btn_meta <= btn;
      btn_sync <= btn_meta;
    end
  end

  //--------------------------------------
  // Debouncer, or not
  //--------------------------------------
  logic btn_clean;  // 1 while pressed

  if (DEBOUNCE) begin : g_debounce
    debounce #(
        .ACTIVE (1'b1)
    ) u_debounce (
        .arst_n (srst_n),
        .clk    (clk),
        .tick   (tick),
        .inp    (btn_sync),
        .out    (btn_clean)
    );
  end
  else begin : g_no_debounce
    assign btn_clean = btn_sync;
  end

  //--------------------------------------
  // Edge detector: 1 now, 0 a clock ago
  //--------------------------------------
  logic btn_q;  // btn_clean, a clock ago

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      btn_q <= 1'b0;
      press <= 1'b0;
    end
    else begin
      btn_q <= btn_clean;
      press <= btn_clean & ~btn_q;
    end
  end

endmodule : button_press

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: GPIO lab 3: LED patterns and buttons
// -----------------------------------------------------------------------------

// ──── i2s_master.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   An I2S master: 16-bit stereo samples in, three pins out, for an I2S DAC
//   or amplifier such as the MAX98357A. One clock, no second clock domain:
//   BCLK is a pin driven by a flop, from a counter.
//
//     wr, wr_data --> FIFO --> frame shift register --> sdata
//                     2**AW     32 bits, MSB first      bclk, lrck
//
//   - BCLK: a period of 2 x BCLK_HALF clocks, low then high, from a counter
//   - a frame: 32 BCLK periods, slot 0 to 31; one sample, left and right
//   - LRCK: low for slots 0 to 15 (left), high for 16 to 31 (right): one
//     period per sample, so the sample rate is clk / (64 x BCLK_HALF)
//   - sdata: a word starts one BCLK after its LRCK edge, MSB first: the left
//     word in slots 1 to 16, the right one in 17 to 31 and 0 of the next
//     frame. This one-BCLK delay is what makes it I2S
//   - lrck and sdata change on BCLK's falling edge; the DAC takes them on
//     the rising one, half a BCLK later: half a period of setup and of hold
//   - the FIFO: at slot 1 the frame takes the next sample. An empty FIFO
//     sends a silent frame (zeros) and pulses underrun: you would hear a
//     click
//   - the start: BCLK and the frames wait for the first sample. Until the
//     FIFO holds one, the pins stay low; then the first frame carries it.
//     Only a FIFO that runs empty later is an underrun
//
//   The three pins come straight from flops, so they leave the chip
//   together, in the I/O blocks.
//==========================================================================

module i2s_master
  import lab_14_pkg::*;
#(
    parameter int BCLK_HALF = 35,  // clocks in half a BCLK period, 2 or more
    parameter int AW        = 5    // the FIFO holds 2**AW samples
) (
    input  logic           clk,
    input  logic           srst_n,

    // the FIFO's write side: a sample a clock at most
    input  logic           wr,        // take wr_data (dropped when full)
    input  sample_t        wr_data,
    output logic           full,
    output logic    [AW:0] level,     // samples waiting
    output logic           underrun,  // one clock: a frame went out silent

    // the pins
    output logic           bclk,
    output logic           lrck,
    output logic           sdata
);

  localparam int PERIOD = 2 * BCLK_HALF;   // clocks in a BCLK period
  localparam int HW     = $clog2(PERIOD);

  //--------------------------------------
  // The sample FIFO: a RAM, two pointers and a count. A LUT RAM, read
  // without a clock: mem[rd_ptr] is the oldest sample. A plain vector, not
  // sample_t: Gowin makes flops of a struct array. Up to 64 words deep: LUT
  // RAM in both tools; Gowin alone would take a block RAM
  //--------------------------------------
  (* ram_style = "distributed" *)
  logic [$bits(sample_t)-1:0] mem[2**AW]  /* synthesis syn_ramstyle = "distributed_ram" */;
  logic [AW-1:0] wr_ptr;
  logic [AW-1:0] rd_ptr;
  logic put;  // a sample goes in
  logic take;  // a frame takes one

  assign full = level[AW];  // level == 2**AW
  assign put  = wr & ~full;

  always_ff @(posedge clk) begin : _ram
    if (put == 1'b1) begin
      mem[wr_ptr] <= wr_data;
    end
  end : _ram

  always_ff @(negedge srst_n or posedge clk) begin : _fifo
    if (srst_n == 1'b0) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
      level  <= '0;
    end
    else begin
      if (put == 1'b1) begin
        wr_ptr <= wr_ptr + 1'b1;
      end
      if (take == 1'b1) begin
        rd_ptr <= rd_ptr + 1'b1;
      end
      level <= level + (AW + 1)'(put) - (AW + 1)'(take);
    end
  end : _fifo

  //--------------------------------------
  // BCLK: cnt counts the clocks of a BCLK period, 0 to PERIOD - 1; the pin
  // is high for the second half. fall: cnt wraps, BCLK goes low at this
  // clock's edge, the moment to change lrck and sdata. The pin's flop takes
  // its value from cnt alone: it drives the pin and nothing else
  //--------------------------------------
  logic [HW-1:0] cnt;
  logic [HW-1:0] cnt_next;
  logic          fall;

  logic          run;  // the first sample came: BCLK runs, for good

  assign fall     = run & (cnt == HW'(PERIOD - 1));
  assign cnt_next = fall ? '0 : cnt + 1'b1;

  always_ff @(negedge srst_n or posedge clk) begin : _bclk
    if (srst_n == 1'b0) begin
      run  <= 1'b0;
      cnt  <= '0;
      bclk <= 1'b0;
    end
    else begin
      run <= run | (level != '0);
      if (run == 1'b1) begin
        cnt  <= cnt_next;
        bclk <= (cnt_next >= HW'(BCLK_HALF));
      end
    end
  end : _bclk

  //--------------------------------------
  // The frame: at each falling edge, the next slot. Slot 1 loads a sample
  // from the FIFO (or silence) and sends its MSB; the other slots send the
  // next bit of the shift register
  //--------------------------------------
  logic    [ 4:0] slot;  // the BCLK period of the frame, 0 to 31
  logic    [ 4:0] next;  // the slot that starts at this falling edge
  logic    [31:0] sh;  // the bits still to send, the next one at the top
  sample_t        frame;  // the sample slot 1 loads

  assign next  = slot + 5'd1;
  assign take  = fall & (next == 5'd1) & (level != '0);
  assign frame = (level != '0) ? sample_t'(mem[rd_ptr]) : '0;

  always_ff @(negedge srst_n or posedge clk) begin : _frame
    if (srst_n == 1'b0) begin
      slot     <= '0;
      sh       <= '0;
      lrck     <= 1'b0;
      sdata    <= 1'b0;
      underrun <= 1'b0;
    end
    else begin
      underrun <= 1'b0;
      if (fall == 1'b1) begin
        slot <= next;
        lrck <= next[4];  // slots 16 to 31: the right word's time
        if (next == 5'd1) begin
          {sdata, sh} <= {frame, 1'b0};
          underrun    <= (level == '0);
        end
        else begin
          {sdata, sh} <= {sh, 1'b0};
        end
      end
    end
  end : _frame

endmodule : i2s_master

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------

// ──── tone_source.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A square wave for the I2S master, written into its FIFO in bursts, as
//   a CPU would: when the FIFO is down to LOW samples, it writes a sample a
//   clock until the FIFO is full.
//
//   The pitch: f Hz at R samples a second is a half period of R / 2f
//   samples, rarely a whole number (C4: 92.15). So each sample adds 2f to
//   acc; when acc reaches R, the wave flips and R comes off acc. What is
//   left over carries on to the next half period: runs of 92 and 93
//   samples, 92.15 on average. No rounding error piles up, the note is in
//   tune. f and R are in tenths of a Hz (note_dhz, RATE_DHZ).
//==========================================================================

module tone_source
  import lab_14_pkg::*;
#(
    parameter int AW       = 5,       // the FIFO holds 2**AW samples
    parameter int LOW      = 16,      // refill at this level
    parameter int RATE_DHZ = 482_143  // the sample rate, tenths of a Hz
) (
    input  logic           clk,
    input  logic           srst_n,

    input  note_t          note,    // S1: which note
    input  vol_t           vol,     // S2: how loud

    input  logic    [AW:0] level,   // the FIFO
    input  logic           full,
    output logic           wr,
    output sample_t        wr_data
);

  localparam int ACC_W = $clog2(2 * RATE_DHZ);  // acc + step < 2R

  logic                    filling;  // a burst is on
  logic        [ACC_W-1:0] acc;  // the half period so far, in units of 2f
  logic        [ACC_W-1:0] step;  // 2f, a flop: the note changes seldom
  logic        [  ACC_W:0] sum;  // acc + 2f
  logic        [ACC_W+1:0] over;  // acc + 2f - R: not negative, the half period is over
  logic                    high;  // the wave's upper half
  logic signed [     15:0] amp;

  assign sum  = {1'b0, acc} + {1'b0, step};
  assign over = {1'b0, sum} - (ACC_W + 2)'(RATE_DHZ);
  assign amp  = amplitude(vol);
  assign wr   = filling & ~full;

  // the same sample left and right: the speaker plays the left one
  always_comb begin : _sample
    wr_data.left  = high ? amp : -amp;
    wr_data.right = wr_data.left;
  end : _sample

  always_ff @(negedge srst_n or posedge clk) begin : _burst
    if (srst_n == 1'b0) begin
      filling <= 1'b0;
    end
    else if (level <= (AW + 1)'(LOW)) begin
      filling <= 1'b1;
    end
    else if (full == 1'b1) begin
      filling <= 1'b0;
    end
  end : _burst

  always_ff @(negedge srst_n or posedge clk) begin : _step
    if (srst_n == 1'b0) begin
      step <= '0;
    end
    else begin
      step <= ACC_W'(2 * note_dhz(note));
    end
  end : _step

  always_ff @(negedge srst_n or posedge clk) begin : _wave
    if (srst_n == 1'b0) begin
      acc  <= '0;
      high <= 1'b1;
    end
    else if (wr == 1'b1) begin
      if (over[ACC_W+1] == 1'b0) begin  // R reached: flip, keep the rest
        acc  <= ACC_W'(over);
        high <= ~high;
      end
      else begin
        acc <= ACC_W'(sum);
      end
    end
  end : _wave

endmodule : tone_source

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------

// ──── lab_14.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 14, the I2S master, on the Tang Nano 20K. No CPU. A note out of the
//   board's speaker: a square wave, 48 214 samples a second, over I2S to
//   the MAX98357A amplifier.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     S1, S2 -> button_press -> note, vol
//     tone_source -> FIFO -> i2s_master -> BCLK, LRCK, DIN -> MAX98357A
//
//   - S1: the next note, C4 to C5, then C4 again
//   - S2: louder, 4 steps of 6 dB, then the quietest again
//   - LED0..LED2: the note (0 C4 ... 7 C5), LED3..LED4: the loudness, a
//     lit LED is a 1; LED5: the FIFO ran empty once (a click)
//   - PA_EN (the amplifier's SD_MODE): high after the reset; high, the
//     MAX98357A plays the left channel
//==========================================================================

module lab_14
  import lab_14_pkg::*;
#(
    parameter int BCLK_HALF = I2S_HALF,  // 35: BCLK 1.54 MHz, 48 214 Hz
    parameter int FIFO_AW   = 5,         // a FIFO of 32 samples, 0.66 ms
    parameter int TICK_CLKS = 540_000    // button samples: every 5 ms
) (
    input  logic       clk_27,    // 27 MHz oscillator
    input  logic       btn_s1,    // S1, S2: 1 while pressed
    input  logic       btn_s2,

    output logic       i2s_bclk,  // to the MAX98357A
    output logic       i2s_lrck,
    output logic       i2s_din,
    output logic       pa_en,

    output logic [5:0] led_n      // LED0..LED5: 0 lights
);

  localparam int TICK_W = $clog2(TICK_CLKS);

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks
  //--------------------------------------
  logic clk;
  logic srst_n;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  //--------------------------------------
  // S1 and S2: a tick every 5 ms for the debouncers, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              tick;
  logic              s1_press;
  logic              s2_press;

  always_ff @(negedge srst_n or posedge clk) begin : _tick
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      tick     <= 1'b0;
    end
    else begin
      tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
      end
      else begin
        tick_cnt <= tick_cnt + 1'b1;
      end
    end
  end : _tick

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn_s1),
      .press  (s1_press)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn_s2),
      .press  (s2_press)
  );

  //--------------------------------------
  // What to play: the note and the loudness, each a counter that wraps
  //--------------------------------------
  note_t note;
  vol_t  vol;

  always_ff @(negedge srst_n or posedge clk) begin : _knobs
    if (srst_n == 1'b0) begin
      note <= '0;
      vol  <= VOL_START;
    end
    else begin
      if (s1_press == 1'b1) begin
        note <= note + 1'b1;
      end
      if (s2_press == 1'b1) begin
        vol <= vol + 1'b1;
      end
    end
  end : _knobs

  //--------------------------------------
  // The sound: tone_source fills the FIFO, i2s_master empties it
  //--------------------------------------
  logic                wr;
  sample_t             wr_data;
  logic                full;
  logic    [FIFO_AW:0] level;
  logic                underrun;

  tone_source #(
      .AW       (FIFO_AW),
      .LOW      (2 ** (FIFO_AW - 1)),          // refill at half full
      .RATE_DHZ (rate_dhz(CLK_HZ, BCLK_HALF))
  ) u_tone (
      .clk     (clk),
      .srst_n  (srst_n),
      .note    (note),
      .vol     (vol),
      .level   (level),
      .full    (full),
      .wr      (wr),
      .wr_data (wr_data)
  );

  i2s_master #(
      .BCLK_HALF (BCLK_HALF),
      .AW        (FIFO_AW)
  ) u_i2s (
      .clk      (clk),
      .srst_n   (srst_n),
      .wr       (wr),
      .wr_data  (wr_data),
      .full     (full),
      .level    (level),
      .underrun (underrun),
      .bclk     (i2s_bclk),
      .lrck     (i2s_lrck),
      .sdata    (i2s_din)
  );

  //--------------------------------------
  // The amplifier on, and the LEDs, low lights: the note, the loudness,
  // a click heard
  //--------------------------------------
  logic clicked;

  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      pa_en   <= 1'b0;
      clicked <= 1'b0;
      led_n   <= '1;
    end
    else begin
      pa_en   <= 1'b1;
      clicked <= clicked | underrun;
      led_n   <= ~{clicked, vol, note};
    end
  end : _leds

endmodule : lab_14

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------

