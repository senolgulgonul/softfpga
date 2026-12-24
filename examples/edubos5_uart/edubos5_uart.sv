// eduBOS5, lab 7: UART. An echo without a CPU: what you type comes back. On the Tang Nano 9K.
// From https://github.com/chili-chips/eduBOS5 (1.labs/07.UART)
// Copyright (c) 2022-2026 Chili.CHIPS, SPDX-License-Identifier: BSD-3-Clause (see LICENSE.txt)
//
// Choose the Tang Nano 9K board and the 25 MHz clock, press Run, open the UART tab
// (115200 baud), click in it and type.
//   S2         pause the echo: the bytes wait in a FIFO of 16. S2 again: they all come out.
//              (In softfpga one click presses a button and the next click lets it go.)
//   LED0, LED1 a byte came in, a byte went out     LED2 paused     LED3 the FIFO is full
//   LED5       a byte was lost (more than 16 while paused)     S1 turns LED4 and LED5 off
//
// Changed for softfpga: CLK_HZ in lab_7_pkg is 25 MHz (it was 108 MHz); "top" and a simple
// "fpga_pll" were added. In the browser the design runs at about 1 MHz, so the times for
// the buttons and the LED flashes are shorter. The other files of the lab are unchanged.

// ──── lab_7_pkg.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 7, UART: the numbers both ends of the line must agree on.
//
//   One bit lasts 1/115200 s. In clocks of 108 MHz that is 937.5 clocks.
//   A counter counts whole clocks, so we round to the nearest whole number.
//   Each bit then comes out a tiny bit long. How long, and does it matter?
//   That is challenge 2 of the README.
//
//   The bonus, 2 Mbaud: 108 MHz / 2 000 000 = 54 clocks a bit, exact. The
//   rate is lab_7's UART_BAUD; its default is UART_BAUD_DEFAULT below (the
//   same parameter as Elreg-Phase2's UART). Any rate other than 115200
//   must be a whole number of clocks a bit: 1, 1.5, 2 or 3 Mbaud.
//
//   The stream test (the bonus): the PC sends CMD_STREAM, then two bytes,
//   burst and gap; the chip then sends packets back to back, until
//   CMD_STOP. A packet is 8 bytes, byte 0 first:
//
//     | seq[7:0] | seq[15:8] | seq[23:16] | seq[31:24] | 55 | AA | FF | sum |
//
//   seq counts the packets from 0; sum makes the 8 bytes add up to 0.
//==========================================================================

package lab_7_pkg;

  localparam int CLK_HZ = 25_000_000;  // softfpga: the 25 MHz clock (was 108_000_000)
  localparam int UART_BAUD_DEFAULT = 115_200;  // the PC's terminal setting; the bonus: 2_000_000

  // clocks per bit, rounded to the nearest whole clock
  function automatic int bit_clks(int clk_hz, int baud);
    return (clk_hz + baud / 2) / baud;
  endfunction

  //--------------------------------------
  // The stream test
  //--------------------------------------
  localparam logic [7:0] CMD_STREAM = 8'h02;  // Ctrl-B, then burst and gap
  localparam logic [7:0] CMD_STOP   = 8'h03;  // Ctrl-C: stop after this packet

  typedef struct packed {
    logic [7:0]  sum;  // [63:56] byte 7: the 8 bytes add up to 0
    logic [7:0]  ff;   // [55:48] byte 6: 0xFF
    logic [7:0]  aa;   // [47:40] byte 5: 0xAA
    logic [7:0]  h55;  // [39:32] byte 4: 0x55
    logic [31:0] seq;  // [31:0] bytes 0 to 3, low byte first
  } packet_t;

  function automatic packet_t make_packet(logic [31:0] seq);
    packet_t p;
    p.seq = seq;
    p.h55 = 8'h55;
    p.aa  = 8'hAA;
    p.ff  = 8'hFF;
    p.sum = 8'h02 - (seq[7:0] + seq[15:8] + seq[23:16] + seq[31:24]);  // 55+AA+FF = 1FE
    return p;
  endfunction

endpackage : lab_7_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------

module top (
  input  logic       clk,            // pin 52
  input  logic       s1, s2,         // buttons: 0 while pressed
  input  logic       rx,             // from the PC (the UART tab)
  output logic       tx,             // to the PC
  output logic [5:0] led_n           // LED0-LED5: 0 lights
);
  lab_7 #(
    .TICK_CLKS  (5_000),             // button samples (125_000 for 5 ms on a real 25 MHz board)
    .FLASH_CLKS (100_000)            // an LED flash (1_250_000 for 50 ms)
  ) lab (.clk_27(clk), .btn({~s2, ~s1}), .uart_rx(rx), .uart_tx(tx), .led_n(led_n));
endmodule

// In place of the Gowin PLL: the clock goes through as it is, a short reset after power-up.
module fpga_pll #(parameter int MULT = 4) (
  input  logic clk_27, force_rst,
  output logic srst_n, clk
);
  logic [1:0] r = '0;
  assign clk = clk_27;
  always_ff @(posedge clk or posedge force_rst)
    if (force_rst) r <= '0;
    else           r <= {r[0], 1'b1};
  assign srst_n = r[1];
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

// ──── uart_rx.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The receiver. No clock comes with the data, so it makes its own
//   timing, from the falling edge of the start bit:
//
//     rx  ‾‾‾‾‾|_____|=== === === === === === === ===|‾‾‾‾‾|
//                 ^     ^   ^   ^   ^   ^   ^   ^   ^     ^
//                 |     sample each data bit in its middle |
//            half a bit: still 0? a real start     the stop bit: 1?
//
//   1. a synchronizer: the pin changes whenever the PC likes, not on our
//      clock. The first flop may go metastable; the second gives it a
//      clock to settle.
//   2. S_IDLE: wait for the line to go low: a start edge.
//   3. S_START: wait half a bit. Still low: a real start bit. High: it was
//      a glitch, back to S_IDLE.
//   4. S_DATA: every BIT_CLKS clocks from there, one sample, in the middle
//      of a data bit: eight of them, bit 0 first.
//   5. S_STOP: one more sample, in the middle of the stop bit. 1: the byte
//      is good (valid). 0: a framing error (ferr), the byte is dropped,
//      and S_BREAK waits for the line to go high again.
//
//   After the stop sample it looks for the next start edge at once, half a
//   bit early. That half bit is the room a sender a little too fast needs.
//==========================================================================

module uart_rx #(
    parameter int BIT_CLKS = 938  // clocks per bit (lab_7_pkg::bit_clks)
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       rx,      // the pin: 1 when idle; asynchronous

    output logic [7:0] data,    // the byte, while valid
    output logic       valid,   // 1 for one clock: a good byte
    output logic       ferr,    // 1 for one clock: a framing error, stop bit 0
    output logic       sample   // 1: rx_sync is sampled now (for the bench and waves)
);

  localparam int CNT_W = $clog2(BIT_CLKS);

  typedef enum logic [2:0] {
    S_IDLE,
    S_START,
    S_DATA,
    S_STOP,
    S_BREAK
  } state_t;

  //--------------------------------------
  // Synchronizer: two flops in a row
  //--------------------------------------
  logic rx_meta;  // may go metastable
  logic rx_sync;  // safe to use

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      rx_meta <= 1'b1;
      rx_sync <= 1'b1;
    end
    else begin
      rx_meta <= rx;
      rx_sync <= rx_meta;
    end
  end

  //--------------------------------------
  // The FSM, and its bit timer
  //--------------------------------------
  state_t             state;
  logic   [CNT_W-1:0] cnt;  // clocks to the next sample, minus one
  logic   [      2:0] nbit;  // which data bit comes next
  logic   [      7:0] shift;  // the data bits so far; the newest at bit 7

  always_comb begin
    sample = (cnt == '0) & ((state == S_START) | (state == S_DATA) | (state == S_STOP));
    data   = shift;
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state <= S_IDLE;
      cnt   <= '0;
      nbit  <= '0;
      valid <= 1'b0;
      ferr  <= 1'b0;
    end
    else begin
      valid <= 1'b0;
      ferr  <= 1'b0;
      if (cnt != '0) begin
        cnt <= cnt - 1'b1;
      end

      unique case (state)
        S_IDLE: begin
          if (rx_sync == 1'b0) begin  // a start edge: wait half a bit
            state <= S_START;
            cnt   <= CNT_W'(BIT_CLKS / 2 - 1);
          end
        end
        S_START: begin
          if (sample) begin
            if (rx_sync == 1'b0) begin  // the middle of the start bit
              state <= S_DATA;
              nbit  <= '0;
              cnt   <= CNT_W'(BIT_CLKS - 1);
            end
            else begin  // high again: a glitch, not a start bit
              state <= S_IDLE;
            end
          end
        end
        S_DATA: begin
          if (sample) begin
            cnt  <= CNT_W'(BIT_CLKS - 1);
            nbit <= nbit + 1'b1;
            if (nbit == 3'd7) begin
              state <= S_STOP;
            end
          end
        end
        S_STOP: begin
          if (sample) begin
            if (rx_sync == 1'b1) begin
              state <= S_IDLE;
              valid <= 1'b1;
            end
            else begin  // the stop bit is 0: a framing error
              state <= S_BREAK;
              ferr  <= 1'b1;
            end
          end
        end
        S_BREAK: begin  // wait for the line to go idle (1) again
          if (rx_sync == 1'b1) begin
            state <= S_IDLE;
          end
        end
        default: begin
          state <= S_IDLE;
        end
      endcase
    end
  end

  // the data bits: each sample goes in at the top, so bit 0, the first
  // one, ends at the bottom after eight. A reset too: the byte steers the
  // lab's commands, so it must never be X
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      shift <= '0;
    end
    else if ((state == S_DATA) & sample) begin
      shift <= {rx_sync, shift[7:1]};
    end
  end

endmodule : uart_rx

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------

// ──── uart_fifo.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A small FIFO: first in, first out. DEPTH bytes in a ring.
//
//     wp: where the next byte goes      rp: the byte that leaves next
//
//         +---+---+---+---+---+---+---+---+
//         |   |   | A | B | C |   |   |   |     3 bytes in: A, B, C
//         +---+---+---+---+---+---+---+---+
//                   ^rp         ^wp
//
//   The pointers have one bit more than the address. The extra bit flips
//   each time a pointer wraps around the ring. So:
//     - empty: wp == rp, all bits;
//     - full:  the addresses are the same, the extra bits differ: wp is a
//       whole lap ahead of rp.
//
//   A write into a full FIFO is lost, and oflow says so for a clock. The
//   oldest byte always waits at rdata ("show-ahead"): no read clock.
//==========================================================================

module uart_fifo #(
    parameter int DEPTH = 16  // bytes; a power of 2
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       wr,      // write wdata (lost when full)
    input  logic [7:0] wdata,
    input  logic       rd,      // the byte at rdata is taken (ignored when empty)
    output logic [7:0] rdata,   // the oldest byte, while not empty

    output logic       empty,
    output logic       full,
    output logic       oflow    // 1 for one clock: a write was lost, the FIFO was full
);

  localparam int AW = $clog2(DEPTH);

  logic [7:0] mem[DEPTH];  // the ring itself

  if ((DEPTH < 2) || ((1 << AW) != DEPTH)) begin : g_bad_depth
    $error("uart_fifo: DEPTH = %0d, must be a power of 2, at least 2", DEPTH);
  end

  logic [AW:0] wp;  // write pointer: the address, and one bit for the laps
  logic [AW:0] rp;  // read pointer

  always_comb begin
    empty = (wp == rp);
    full  = (wp[AW] != rp[AW]) & (wp[AW-1:0] == rp[AW-1:0]);
    rdata = mem[rp[AW-1:0]];
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      wp    <= '0;
      rp    <= '0;
      oflow <= 1'b0;
    end
    else begin
      oflow <= wr & full;
      if (wr & ~full) begin
        wp <= wp + 1'b1;
      end
      if (rd & ~empty) begin
        rp <= rp + 1'b1;
      end
    end
  end

  // a write: a small RAM, no reset
  always_ff @(posedge clk) begin
    if (wr & ~full) begin
      mem[wp[AW-1:0]] <= wdata;
    end
  end

endmodule : uart_fifo

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------

// ──── uart_tx.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The transmitter. One frame, 8N1, LSB first:
//
//     idle  start  D0  D1  D2  D3  D4  D5  D6  D7  stop  idle
//     ‾‾‾‾‾|_____|=== === === === === === === ===|‾‾‾‾‾|‾‾‾‾‾
//            0      the byte, bit 0 first           1
//
//   Every bit lasts BIT_CLKS clocks: a down-counter, cnt, says when the
//   bit is over. A shift register hands out the data bits, bit 0 first.
//   The pin comes straight from a flop (tx), so it never glitches.
//
//   valid/take: a byte waits at data while valid is 1. The transmitter
//   takes it (take = 1 for one clock) when it is idle, or in the very last
//   clock of a stop bit: back to back bytes, no gap.
//==========================================================================

module uart_tx #(
    parameter int BIT_CLKS = 938  // clocks per bit (lab_7_pkg::bit_clks)
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       valid,   // a byte waits at data
    input  logic [7:0] data,
    output logic       take,    // 1: the byte is taken now

    output logic       tx       // the pin: 1 when idle
);

  localparam int CNT_W = $clog2(BIT_CLKS);

  typedef enum logic [1:0] {
    S_IDLE,
    S_START,
    S_DATA,
    S_STOP
  } state_t;

  state_t             state;
  logic   [CNT_W-1:0] cnt;  // clocks left in this bit, minus one
  logic   [      2:0] nbit;  // which data bit is on the pin
  logic   [      7:0] shift;  // the data bits still to send, next one at bit 0
  logic               bit_end;

  always_comb begin
    bit_end = (cnt == '0);
    take    = valid & ((state == S_IDLE) | ((state == S_STOP) & bit_end));
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state <= S_IDLE;
      cnt   <= '0;
      nbit  <= '0;
      tx    <= 1'b1;
    end
    else begin
      if (bit_end) begin
        cnt <= CNT_W'(BIT_CLKS - 1);
      end
      else begin
        cnt <= cnt - 1'b1;
      end

      if (take) begin  // a new frame: the start bit, 0
        state <= S_START;
        tx    <= 1'b0;
        cnt   <= CNT_W'(BIT_CLKS - 1);
      end
      else begin
        unique case (state)
          S_IDLE: begin
            cnt <= '0;
          end
          S_START: begin
            if (bit_end) begin
              state <= S_DATA;
              nbit  <= '0;
              tx    <= shift[0];
            end
          end
          S_DATA: begin
            if (bit_end) begin
              if (nbit == 3'd7) begin
                state <= S_STOP;
                tx    <= 1'b1;
              end
              else begin
                nbit <= nbit + 1'b1;
                tx   <= shift[1];
              end
            end
          end
          S_STOP: begin
            if (bit_end) begin
              state <= S_IDLE;
            end
          end
          default: begin
            state <= S_IDLE;
          end
        endcase
      end
    end
  end

  // the data bits: loaded with the byte, shifted right after each one
  always_ff @(posedge clk) begin
    if (take) begin
      shift <= data;
    end
    else if ((state == S_DATA) & bit_end) begin
      shift <= shift >> 1;
    end
  end

endmodule : uart_tx

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------

// ──── uart_stream.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The stream test (the bonus): how fast can the FPGA talk to the PC?
//   It hands uart_tx packets of 8 bytes (lab_7_pkg::packet_t), in bursts,
//   with idle line between them:
//
//     |<---- burst: B packets ---->|<- gap: G packets of idle ->|<-- burst
//     [pkt 0][pkt 1] ... [pkt B-1]  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾  [pkt B] ...
//
//   The packets of a burst go back to back. The line then rests for
//   G x 8 byte times, to the clock: on average the stream runs at
//   B / (B + G) of the line rate. G = 0: no gaps at all. B = 0 means 256.
//
//   start loads B and G and begins at packet 0. stop ends the stream at
//   the end of a packet, so the PC always gets whole packets.
//
//   STREAM_BUG plants a bug, for the bench only (0: none):
//     1: the gap forgets the frame still on the line: one byte too short
//==========================================================================

module uart_stream
  import lab_7_pkg::*;
#(
    parameter int BIT_CLKS   = 938,  // clocks per bit, as uart_tx's
    parameter int STREAM_BUG = 0     // the bench: a planted bug (1)
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       start,   // 1 for one clock: begin, with burst and gap
    input  logic       stop,    // 1 for one clock: end after this packet
    input  logic [7:0] burst,   // B: packets a burst (0: 256)
    input  logic [7:0] gap,     // G: idle line after a burst, in packets

    output logic       valid,   // to uart_tx: a byte waits at data
    output logic [7:0] data,
    input  logic       take,    // uart_tx takes it

    output logic       active   // 1 while the stream owns the line
);

  localparam int SLOT_CLKS = 10 * BIT_CLKS;      // a byte time: 10 bits
  localparam int SLOT_W    = $clog2(SLOT_CLKS);

  typedef enum logic [1:0] {
    S_OFF,
    S_SEND,
    S_GAP
  } state_t;

  state_t               state;
  logic    [      31:0] seq;  // this packet's number
  logic    [       2:0] nbyte;  // which of its 8 bytes is next
  logic    [       7:0] left;  // packets left in this burst, minus one
  logic    [       7:0] burst_q;  // B and G, as start gave them
  logic    [       7:0] gap_q;
  logic    [SLOT_W-1:0] slot_cnt;  // clocks left in this byte time, minus one
  logic    [      10:0] slots;  // byte times left in the gap
  logic                 gap_done;  // the gap is over: the next burst may go
  logic                 stop_req;  // stop at the end of this packet
  logic                 took;  // uart_tx took a byte a clock ago
  logic                 pkt_end;  // ... and it was a packet's last
  logic    [       1:0] settle;  // 1s: seq or nbyte just changed, data not yet
  packet_t              fresh;  // this packet, made from seq now
  packet_t              pkt;  // the same, but its sum from sum_q
  logic    [       7:0] sum_q;  // the sum, a clock behind seq

  // take goes into one flop, took, and nothing else: all the rest works a
  // clock later. uart_tx is busy for a whole frame then, so valid may stay
  // up meanwhile
  always_comb begin
    pkt_end = took & (nbyte == 3'd7);
    fresh   = make_packet(seq);
    pkt     = fresh;
    pkt.sum = sum_q;
    valid   = ((state == S_SEND) & (settle == '0)) | ((state == S_GAP) & gap_done & ~stop_req);
    active  = (state != S_OFF);
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state    <= S_OFF;
      seq      <= '0;
      nbyte    <= '0;
      left     <= '0;
      burst_q  <= '0;
      gap_q    <= '0;
      slot_cnt <= '0;
      slots    <= '0;
      gap_done <= 1'b0;
      stop_req <= 1'b0;
      took     <= 1'b0;
    end
    else begin
      took <= take;
      if (stop) begin
        stop_req <= 1'b1;
      end
      if (took) begin
        nbyte <= nbyte + 1'b1;
      end
      if (pkt_end) begin
        seq <= seq + 1'b1;
      end

      unique case (state)
        S_OFF: begin
          if (start) begin
            state    <= S_SEND;
            seq      <= '0;
            nbyte    <= '0;
            burst_q  <= burst;
            gap_q    <= gap;
            left     <= burst - 1'b1;
            stop_req <= 1'b0;
          end
        end
        S_SEND: begin
          if (pkt_end) begin
            left <= left - 1'b1;
            if (stop_req) begin  // between packets: done
              state <= S_OFF;
            end
            else if ((left == '0) & (gap_q != '0)) begin  // the burst is over: rest
              state    <= S_GAP;
              left     <= burst_q - 1'b1;
              slot_cnt <= SLOT_W'(SLOT_CLKS - 2);  // took is a clock late
              // G x 8 byte times of idle, plus the frame now going out
              slots    <= {gap_q, 3'b000} + ((STREAM_BUG == 1) ? 11'd0 : 11'd1);
            end
            else if (left == '0) begin
              left <= burst_q - 1'b1;
            end
          end
        end
        S_GAP: begin
          if (took) begin  // the next burst has begun
            state    <= S_SEND;
            gap_done <= 1'b0;
          end
          else if (stop_req) begin
            state    <= S_OFF;
            gap_done <= 1'b0;
          end
          else if (gap_done) begin  // wait for uart_tx (S2 may pause it)
          end
          else if (slot_cnt != '0) begin
            slot_cnt <= slot_cnt - 1'b1;
            gap_done <= (slot_cnt == SLOT_W'(1)) & (slots == 11'd1);
          end
          else begin  // a byte time is over
            slot_cnt <= SLOT_W'(SLOT_CLKS - 1);
            slots    <= slots - 1'b1;
          end
        end
        default: begin
          state <= S_OFF;
        end
      endcase
    end
  end

  // the byte for uart_tx, from flops: the sum a clock after seq, the
  // byte a clock after that. Two clocks of wait (settle) after each byte
  // cost nothing, and keep the adders and the byte mux off uart_tx's path
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      sum_q  <= '0;
      data   <= '0;
      settle <= '0;
    end
    else begin
      sum_q  <= fresh.sum;
      data   <= pkt[8*nbyte+:8];
      settle <= {settle[0], took | start};
    end
  end

endmodule : uart_stream

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------

// ──── lab_7.sv ────
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 7, UART, on the Tang Nano 20K: an echo. No CPU. Every byte the PC
//   sends comes back. The UART pins go to the BL616, the board's USB-serial
//   chip: the PC sees a serial port at 115200 baud, 8N1.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     PC -> BL616 -> uart_rx -> uart_fifo -> uart_tx -> BL616 -> PC
//
//   - S2: pause the echo, or let it go on. Paused, the bytes pile up in
//     the FIFO: type more than FIFO_DEPTH, and the rest is lost.
//   - S1: clear the two error LEDs
//   - LED0: a byte came in; LED1: a byte went out (each a short flash)
//   - LED2: paused; LED3: the FIFO is full
//   - LED4: a framing error was seen; LED5: a byte was lost (FIFO full)
//
//   The bonus: UART_BAUD 2_000_000 (2 Mbaud), and the stream test. Ctrl-B
//   and two bytes, burst and gap, start a stream of packets to the PC
//   (uart_stream); Ctrl-C stops it. The echo rests meanwhile.
//==========================================================================

module lab_7
  import lab_7_pkg::*;
#(
    parameter int UART_BAUD  = UART_BAUD_DEFAULT,  // 115200; the bonus: 2_000_000
    parameter int FIFO_DEPTH = 16,                 // bytes
    parameter int TICK_CLKS  = 540_000,            // button samples: every 5 ms
    parameter int FLASH_CLKS = 5_400_000,          // an LED flash: 50 ms
    parameter int STREAM_BUG = 0                   // the bench: a bug planted in uart_stream
) (
    input  logic       clk_27,   // 27 MHz oscillator
    input  logic [1:0] btn,      // S1 (btn[0]), S2 (btn[1]): 1 while pressed
    input  logic       uart_rx,  // from the BL616: what the PC sends
    output logic       uart_tx,  // to the BL616: what the PC gets
    output logic [5:0] led_n     // LED0..LED5: 0 lights
);

  localparam int BIT_CLKS = bit_clks(CLK_HZ, UART_BAUD);  // 938; 54 at 2 Mbaud
  localparam int TICK_W   = $clog2(TICK_CLKS);
  localparam int FLASH_W  = $clog2(FLASH_CLKS + 1);

  // 115200 is rounded (937.5 clocks); a faster rate must be a whole number
  // of clocks a bit, or its error adds up bit by bit
  if (((UART_BAUD != 115_200) && ((CLK_HZ % UART_BAUD) != 0)) || (BIT_CLKS < 8)) begin : g_bad_baud
    $error(
        "lab_7: UART_BAUD = %0d is not a whole number (>= 8) of clocks a bit at %0d Hz",
        UART_BAUD,
        CLK_HZ
    );
  end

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
  // The buttons: a tick every 5 ms for the debouncers, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              tick;
  logic              clear;  // S1
  logic              pause_press;  // S2

  always_ff @(negedge srst_n or posedge clk) begin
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
  end

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn[0]),
      .press  (clear)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn[1]),
      .press  (pause_press)
  );

  //--------------------------------------
  // The echo: receiver -> FIFO -> transmitter
  //--------------------------------------
  logic [7:0] rx_data;
  logic       rx_valid;
  logic       rx_ferr;
  logic [7:0] tx_data;
  logic       tx_take;
  logic       fifo_empty;
  logic       fifo_full;
  logic       fifo_oflow;
  logic       paused;
  logic       tx_valid;  // a byte for the transmitter, not paused
  logic       fifo_wr;  // a typed byte for the echo
  logic [7:0] fifo_data;
  logic       fifo_rd;  // the echo's byte goes out
  logic       st_take;  // the stream's byte goes out
  logic       st_start;  // the stream test (the bonus)
  logic       st_stop;
  logic       st_valid;
  logic [7:0] st_data;
  logic       st_active;

  uart_rx #(
      .BIT_CLKS (BIT_CLKS)
  ) u_rx (
      .clk    (clk),
      .srst_n (srst_n),
      .rx     (uart_rx),
      .data   (rx_data),
      .valid  (rx_valid),
      .ferr   (rx_ferr),
      .sample (  /*LINT:OK*/)  // for the bench and the waves
  );

  // challenge 1 changes the byte here, on its way into the FIFO
  uart_fifo #(
      .DEPTH (FIFO_DEPTH)
  ) u_fifo (
      .clk    (clk),
      .srst_n (srst_n),
      .wr     (fifo_wr),
      .wdata  (rx_data),
      .rd     (fifo_rd),
      .rdata  (fifo_data),
      .empty  (fifo_empty),
      .full   (fifo_full),
      .oflow  (fifo_oflow)
  );

  // the transmitter sends the echo, or the stream while it runs
  always_comb begin
    tx_valid = ~paused & (st_active ? st_valid : ~fifo_empty);
    tx_data  = st_active ? st_data : fifo_data;
    fifo_rd  = tx_take & ~st_active;
    st_take  = tx_take & st_active;
  end

  uart_tx #(
      .BIT_CLKS (BIT_CLKS)
  ) u_tx (
      .clk    (clk),
      .srst_n (srst_n),
      .valid  (tx_valid),
      .data   (tx_data),
      .take   (tx_take),
      .tx     (uart_tx)
  );

  //--------------------------------------
  // The stream test: Ctrl-B, burst, gap starts it; Ctrl-C stops it. Every
  // other byte goes to the echo, but not while the stream runs
  //--------------------------------------
  typedef enum logic [1:0] {
    C_ECHO,   // the next byte is typed, or a command
    C_BURST,  // the next byte is the burst
    C_GAP     // the next byte is the gap
  } cmd_t;

  cmd_t       cmd;
  logic [7:0] st_burst;

  always_comb begin
    fifo_wr  = rx_valid
             & (cmd == C_ECHO)
             & ~st_active
             & (rx_data != CMD_STREAM)
             & (rx_data != CMD_STOP);
    st_start = rx_valid & (cmd == C_GAP);
    st_stop = rx_valid & (cmd == C_ECHO) & (rx_data == CMD_STOP);
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      cmd      <= C_ECHO;
      st_burst <= '0;
    end
    else if (rx_valid) begin
      unique case (cmd)
        C_ECHO: begin
          if (rx_data == CMD_STREAM) begin
            cmd <= C_BURST;
          end
        end
        C_BURST: begin
          cmd      <= C_GAP;
          st_burst <= rx_data;
        end
        default: begin  // C_GAP: rx_data is the gap; st_start goes
          cmd <= C_ECHO;
        end
      endcase
    end
  end

  uart_stream #(
      .BIT_CLKS   (BIT_CLKS),
      .STREAM_BUG (STREAM_BUG)
  ) u_stream (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (st_start),
      .stop   (st_stop),
      .burst  (st_burst),
      .gap    (rx_data),
      .valid  (st_valid),
      .data   (st_data),
      .take   (st_take),
      .active (st_active)
  );

  //--------------------------------------
  // S2 pauses; the error flags stay until S1
  //--------------------------------------
  logic seen_ferr;
  logic seen_oflow;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      paused     <= 1'b0;
      seen_ferr  <= 1'b0;
      seen_oflow <= 1'b0;
    end
    else begin
      if (pause_press) begin
        paused <= ~paused;
      end
      seen_ferr  <= ~clear & (seen_ferr | rx_ferr);
      seen_oflow <= ~clear & (seen_oflow | fifo_oflow);
    end
  end

  //--------------------------------------
  // The flashes: a byte lasts 87 us, far too short to see. Each one lights
  // its LED for FLASH_CLKS clocks
  //--------------------------------------
  logic [FLASH_W-1:0] flash_rx;
  logic [FLASH_W-1:0] flash_tx;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      flash_rx <= '0;
      flash_tx <= '0;
    end
    else begin
      if (rx_valid) begin
        flash_rx <= FLASH_W'(FLASH_CLKS);
      end
      else if (flash_rx != '0) begin
        flash_rx <= flash_rx - 1'b1;
      end
      if (tx_take) begin
        flash_tx <= FLASH_W'(FLASH_CLKS);
      end
      else if (flash_tx != '0) begin
        flash_tx <= flash_tx - 1'b1;
      end
    end
  end

  //--------------------------------------
  // The LED pins: low lights
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~{seen_oflow, seen_ferr, fifo_full, paused, |flash_tx, |flash_rx};
    end
  end

endmodule : lab_7

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
