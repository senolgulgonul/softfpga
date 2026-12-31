// A musical Christmas card. Set the clock to 1 MHz, press Run and open the VGA tab.
// sw[0] = 0: MERRY CHRISTMAS, sw[0] = 1: HAPPY NEW YEAR 2027
// The tune is "We Wish You a Merry Christmas" (traditional), on the speaker pin.
// Every note changes the lights on the tree and shows itself on the LEDs.
// Senol Gulgonul, MIT license
module top (
  input  clk,
  input  [0:0] sw,
  output hsync, vsync,
  output [1:0] r, g, b,
  output speaker,
  output [7:0] led
);
  wire [7:0] x;
  wire [6:0] y;
  wire visible;
  vga_sync sync (.clk(clk), .x(x), .y(y), .hsync(hsync), .vsync(vsync), .visible(visible));

  wire [5:0] step;                              // which note of the tune is playing
  music tune (.clk(clk), .speaker(speaker), .led(led), .step(step));

  wire letter;
  wire [3:0] place;                             // which letter of the line, 0-8
  greeting words (.clk(clk), .x(x), .y(y), .new_year(sw[0]), .on(letter), .place(place));

  // 40 frames per second
  reg [7:0] frame = 0;
  always @(posedge clk)
    if (x == 0 && y == 120) frame <= frame + 1;

  // ---- snow: every 8 pixels wide column has its own flake, at its own height ----
  wire [4:0] col  = x[7:3];
  wire [5:0] near = y - frame[6:1] + {col[0], col[2], col[1], col[3], col[0], col[4]} + {col, 3'b0};
  wire [5:0] far  = y - frame[7:2] + {col[1], col[0], col[3], col[2], col[4], 1'b1} + {col, 2'b0};
  wire flake_near = (near[5:1] == 0) && (x[2:1] == {col[1] ^ near[5], col[0]});
  wire flake_far  = (far == 0) && (x[2:0] == {col[0], col[2], ~col[1]});

  // ---- the tree: three triangles, 80 is the middle ----
  wire [7:0] dx = (x >= 80) ? x - 80 : 80 - x;  // distance from the middle
  reg  [5:0] half;                              // half the width of the tree on this line
  always @(*)
    if      (y < 49)  half = 0;
    else if (y < 63)  half = y - 48;            //  1-14
    else if (y < 80)  half = y - 57;            //  6-22
    else if (y < 100) half = y - 69;            // 11-30
    else              half = 0;
  wire tree  = dx < half;
  wire rim   = tree && (dx + 2 >= half);
  wire trunk = (y >= 100) && (y < 109) && (dx < 4);
  wire star  = (y >= 41 && y < 52) &&
               ((dx == 0) || (y >= 45 && y < 48 && dx < 6 - {y != 46, 1'b0}) || (y >= 43 && y < 50 && dx < 2));

  // the lights: one in every 8 x 8 square, every other row moved by 4 pixels
  wire [7:0] lx = x + {y[3], 2'b0};
  wire light = tree && !rim && (lx[2:0] >= 3 && lx[2:0] < 5) && (y[2:0] >= 3 && y[2:0] < 5);
  wire [1:0] light_kind = lx[4:3] + y[4:3] + step[1:0];

  // ---- the house ----
  wire [7:0] hx = (x >= 27) ? x - 27 : 27 - x;
  wire wall    = (hx < 15) && (y >= 86) && (y < 110);
  wire roof    = (y >= 70) && (y < 86) && (hx < y - 67);
  wire roof_snow = roof && (y < 74 || hx + 4 >= y - 67);
  wire chimney = (x >= 34) && (x < 39) && (y >= 68) && (y < 80);
  wire window  = (x >= 31) && (x < 39) && (y >= 91) && (y < 99) && (x != 35) && (y != 95);
  wire door    = (x >= 17) && (x < 25) && (y >= 95) && (y < 110);

  // ---- the snowman: a picture of 16 x 24 pixels ----
  wire [1:0] man;                               // 0 nothing, 1 black, 2 white, 3 red
  wire in_man = (x >= 124) && (x < 140) && (y >= 84) && (y < 108);
  wire [7:0] man_x = x - 124;
  wire [6:0] man_y = y - 84;
  snowman picture (.x(man_x[3:0]), .y(man_y[4:0]), .color(man));

  // ---- the ground: low hills ----
  wire [2:0] hill = x[5] ? ~x[4:2] : x[4:2];
  wire ground = y >= 109 - hill[2:1];

  // ---- the sky: darker at the top, a moon and a few stars that twinkle ----
  wire [7:0] mx = (x >= 143) ? x - 143 : 143 - x;
  wire [6:0] my = (y >= 52) ? y - 52 : 52 - y;
  wire moon = (mx < 8) && (my < 8) && (mx + my < 11);
  wire twinkle = (y < 72) && (x[3:0] == {y[5:4], ~y[5], 1'b1}) && (y[3:0] == {x[4], x[6:5], x[7]})
                 && (x[5:4] != frame[6:5]);
  wire dither = x[0] ^ y[0];
  wire [1:0] sky = (y < 40) ? 2'd1 : (y < 72) ? {dither, ~dither} : 2'd2;

  // the color of a letter moves on with every note; two bits, so that 3 + 1 is 0 again
  wire [1:0] letter_kind = place[1:0] + step[1:0];

  // ---- what is in front wins ----
  reg [5:0] color;                              // {r, g, b}
  always @(*)
    if (letter)
      case (letter_kind)
        0:       color = 6'b11_01_01;           // red
        1:       color = 6'b11_11_01;           // yellow
        2:       color = 6'b01_11_01;           // green
        default: color = 6'b11_11_11;           // white
      endcase
    else if (flake_near)           color = (y < 40) ? 6'b01_01_10 : 6'b11_11_11;   // dim behind the text
    else if (star)                 color = step[0] ? 6'b11_11_10 : 6'b11_11_00;
    else if (in_man && man != 0)
      case (man)
        1:       color = 6'b00_00_00;
        2:       color = 6'b11_11_11;
        default: color = 6'b11_00_00;
      endcase
    else if (light)
      case (light_kind)
        0:       color = 6'b11_00_00;           // red
        1:       color = 6'b11_11_00;           // yellow
        2:       color = 6'b00_11_11;           // cyan
        default: color = 6'b11_01_11;           // pink
      endcase
    else if (rim)                  color = 6'b01_11_01;
    else if (tree)                 color = 6'b00_10_00;
    else if (trunk)                color = 6'b10_01_00;
    else if (ground)               color = (y >= 114 && dither) ? 6'b10_10_11 : 6'b11_11_11;
    else if (window)               color = 6'b11_11_00;
    else if (door)                 color = 6'b01_00_00;
    else if (roof_snow)            color = 6'b11_11_11;
    else if (roof)                 color = 6'b10_00_00;
    else if (wall)                 color = 6'b10_01_00;
    else if (chimney)              color = (y < 70) ? 6'b11_11_11 : 6'b10_01_01;
    else if (flake_far)            color = 6'b10_10_11;
    else if (moon)                 color = 6'b11_11_10;
    else if (twinkle)              color = 6'b10_10_10;
    else                           color = {4'b0, sky};

  assign {r, g, b} = visible ? color : 6'b0;
endmodule

// Two lines of nine letters. A letter is 5 x 7 dots, a dot is 2 x 2 pixels.
module greeting (
  input  clk,
  input  [7:0] x,
  input  [6:0] y,
  input  new_year,
  output on,
  output reg [3:0] place                        // 0-8: which letter of the line
);
  localparam LEFT = 27, TOP1 = 5, TOP2 = 23;

  // x runs from left to right, so counting replaces a division by 12
  reg [3:0] px = 0;                             // 0-11: pixel inside the letter
  initial place = 0;
  always @(posedge clk)
    if (x == LEFT - 1) begin
      px    <= 0;
      place <= 0;
    end else if (px == 11) begin
      px    <= 0;
      place <= (place == 15) ? 15 : place + 1;  // 15: wait for the next line
    end else
      px <= px + 1;

  wire line2 = (y >= TOP2);
  wire [6:0] py = y - (line2 ? TOP2 : TOP1);
  wire inside = (x >= LEFT) && (place < 9) && (px < 10) && (py < 14);

  // the text, 8 bits for each letter
  wire [71:0] text = new_year ? (line2 ? "YEAR 2027" : "HAPPY NEW")
                              : (line2 ? "CHRISTMAS" : "  MERRY  ");
  reg [7:0] char;
  always @(*)
    case (place)
      0:       char = text[71:64];
      1:       char = text[63:56];
      2:       char = text[55:48];
      3:       char = text[47:40];
      4:       char = text[39:32];
      5:       char = text[31:24];
      6:       char = text[23:16];
      7:       char = text[15:8];
      default: char = text[7:0];
    endcase

  // the font: 7 rows of 5 dots, the top row first
  reg [34:0] dots;
  always @(*)
    case (char)
      "A":     dots = 35'b01110_10001_10001_11111_10001_10001_10001;
      "C":     dots = 35'b01111_10000_10000_10000_10000_10000_01111;
      "E":     dots = 35'b11111_10000_10000_11110_10000_10000_11111;
      "H":     dots = 35'b10001_10001_10001_11111_10001_10001_10001;
      "I":     dots = 35'b01110_00100_00100_00100_00100_00100_01110;
      "M":     dots = 35'b10001_11011_10101_10101_10001_10001_10001;
      "N":     dots = 35'b10001_11001_10101_10011_10001_10001_10001;
      "P":     dots = 35'b11110_10001_10001_11110_10000_10000_10000;
      "R":     dots = 35'b11110_10001_10001_11110_10100_10010_10001;
      "S":     dots = 35'b01111_10000_10000_01110_00001_00001_11110;
      "T":     dots = 35'b11111_00100_00100_00100_00100_00100_00100;
      "W":     dots = 35'b10001_10001_10001_10101_10101_11011_10001;
      "Y":     dots = 35'b10001_10001_01010_00100_00100_00100_00100;
      "0":     dots = 35'b01110_10001_10011_10101_11001_10001_01110;
      "2":     dots = 35'b01110_10001_00001_00110_01000_10000_11111;
      "7":     dots = 35'b11111_00001_00010_00100_01000_01000_01000;
      default: dots = 35'b0;
    endcase

  reg [4:0] row;
  always @(*)
    case (py[3:1])
      0:       row = dots[34:30];
      1:       row = dots[29:25];
      2:       row = dots[24:20];
      3:       row = dots[19:15];
      4:       row = dots[14:10];
      5:       row = dots[9:5];
      default: row = dots[4:0];
    endcase
  wire [2:0] column = 4 - px[3:1];
  assign on = inside && row[column];
endmodule

// Each digit is one pixel: 0 nothing, 1 black, 2 white, 3 red.
module snowman (
  input  [3:0] x,
  input  [4:0] y,
  output [1:0] color
);
  reg [31:0] row;                               // base 4: 16 digits of 2 bits
  always @(*)
    case (y)
      0:       row = 32'b00_00_00_00_00_01_01_01_01_01_01_00_00_00_00_00;
      1:       row = 32'b00_00_00_00_00_01_01_01_01_01_01_00_00_00_00_00;
      2:       row = 32'b00_00_00_00_00_11_11_11_11_11_11_00_00_00_00_00;
      3:       row = 32'b00_00_00_01_01_01_01_01_01_01_01_01_01_00_00_00;
      4:       row = 32'b00_00_00_00_00_10_10_10_10_10_10_00_00_00_00_00;
      5:       row = 32'b00_00_00_00_10_10_01_10_10_01_10_10_00_00_00_00;
      6:       row = 32'b00_00_00_00_10_10_10_10_10_10_10_10_00_00_00_00;
      7:       row = 32'b00_00_00_00_10_10_10_11_11_11_10_10_00_00_00_00;
      8:       row = 32'b00_00_00_00_10_10_10_10_10_10_10_10_00_00_00_00;
      9:       row = 32'b01_00_00_00_00_11_11_11_11_11_11_00_00_00_00_01;
      10:      row = 32'b00_01_00_00_11_11_11_11_11_11_11_11_00_00_01_00;
      11:      row = 32'b00_00_01_10_10_10_10_10_10_11_11_10_10_01_00_00;
      12:      row = 32'b00_00_00_10_10_10_10_01_10_11_11_10_10_00_00_00;
      13:      row = 32'b00_00_10_10_10_10_10_10_10_11_11_10_10_10_00_00;
      14:      row = 32'b00_00_10_10_10_10_10_10_10_10_10_10_10_10_00_00;
      15:      row = 32'b00_00_10_10_10_10_10_01_10_10_10_10_10_10_00_00;
      16:      row = 32'b00_10_10_10_10_10_10_10_10_10_10_10_10_10_10_00;
      17:      row = 32'b00_10_10_10_10_10_10_10_10_10_10_10_10_10_10_00;
      18:      row = 32'b00_10_10_10_10_10_10_01_10_10_10_10_10_10_10_00;
      19:      row = 32'b00_10_10_10_10_10_10_10_10_10_10_10_10_10_10_00;
      20:      row = 32'b00_10_10_10_10_10_10_10_10_10_10_10_10_10_10_00;
      21:      row = 32'b00_00_10_10_10_10_10_10_10_10_10_10_10_10_00_00;
      22:      row = 32'b00_00_10_10_10_10_10_10_10_10_10_10_10_10_00_00;
      default: row = 32'b00_00_00_10_10_10_10_10_10_10_10_10_10_00_00_00;
    endcase
  assign color = row[{~x, 1'b0} +: 2];
endmodule

// "We Wish You a Merry Christmas" as a square wave.
module music (
  input  clk,
  output reg speaker,
  output reg [7:0] led,
  output reg [5:0] step
);
  localparam CLK_HZ = 1_000_000;
  localparam EIGHTH = CLK_HZ * 18 / 100;        // 0.18 s: an eighth note
  localparam LAST   = 51;

  localparam G4 = 3'd0, A4 = 3'd1, B4 = 3'd2, C5 = 3'd3, D5 = 3'd4, E5 = 3'd5, F5 = 3'd6, G5 = 3'd7;

  // the tune: {length in eighths, note}
  reg [5:0] now;
  always @(*)
    case (step)
      // We wish you a merry Christmas (three times), and a happy new year
      0:  now = {3'd2, G4};
      1:  now = {3'd2, C5};  2:  now = {3'd1, C5};  3:  now = {3'd1, D5};  4:  now = {3'd1, C5};  5:  now = {3'd1, B4};
      6:  now = {3'd2, A4};  7:  now = {3'd2, A4};  8:  now = {3'd2, A4};
      9:  now = {3'd2, D5};  10: now = {3'd1, D5};  11: now = {3'd1, E5};  12: now = {3'd1, D5};  13: now = {3'd1, C5};
      14: now = {3'd2, B4};  15: now = {3'd2, G4};  16: now = {3'd2, G4};
      17: now = {3'd2, E5};  18: now = {3'd1, E5};  19: now = {3'd1, F5};  20: now = {3'd1, E5};  21: now = {3'd1, D5};
      22: now = {3'd2, C5};  23: now = {3'd2, A4};  24: now = {3'd1, G4};  25: now = {3'd1, G4};
      26: now = {3'd2, A4};  27: now = {3'd2, D5};  28: now = {3'd2, B4};
      29: now = {3'd4, C5};
      // Good tidings we bring ...
      30: now = {3'd2, G4};
      31: now = {3'd2, C5};  32: now = {3'd2, C5};  33: now = {3'd2, C5};
      34: now = {3'd4, B4};  35: now = {3'd2, B4};
      36: now = {3'd2, C5};  37: now = {3'd2, B4};  38: now = {3'd2, A4};
      39: now = {3'd4, G4};  40: now = {3'd2, D5};
      41: now = {3'd2, E5};  42: now = {3'd2, D5};  43: now = {3'd2, C5};
      44: now = {3'd2, G5};  45: now = {3'd2, G4};  46: now = {3'd1, G4};  47: now = {3'd1, G4};
      48: now = {3'd2, A4};  49: now = {3'd2, D5};  50: now = {3'd2, B4};
      default: now = {3'd4, C5};
    endcase

  // half a period of each note, in clocks
  reg [10:0] half;
  always @(*)
    case (now[2:0])
      G4:      half = CLK_HZ / (2 * 392);
      A4:      half = CLK_HZ / (2 * 440);
      B4:      half = CLK_HZ / (2 * 494);
      C5:      half = CLK_HZ / (2 * 523);
      D5:      half = CLK_HZ / (2 * 587);
      E5:      half = CLK_HZ / (2 * 659);
      F5:      half = CLK_HZ / (2 * 698);
      default: half = CLK_HZ / (2 * 784);       // G5
    endcase

  // time: eighths, and a short silence at the end of every note
  reg [17:0] clocks = 0;
  reg [2:0]  eighths = 0;
  wire tick = (clocks == EIGHTH - 1);
  wire last = (eighths == now[5:3] - 3'd1);
  wire gap  = last && (clocks > EIGHTH - CLK_HZ / 40);
  initial step = 0;
  always @(posedge clk) begin
    clocks <= tick ? 0 : clocks + 1;
    if (tick) begin
      eighths <= last ? 0 : eighths + 1;
      if (last) step <= (step == LAST) ? 0 : step + 1;
    end
  end

  // the square wave
  reg [10:0] count = 0;
  initial begin speaker = 0; led = 0; end
  always @(posedge clk) begin
    if (gap) begin
      count   <= 0;
      speaker <= 0;
    end else if (count == half - 1) begin
      count   <= 0;
      speaker <= ~speaker;
    end else
      count <= count + 1;
    led <= gap ? 0 : 1 << now[2:0];
  end
endmodule

// Counts through the picture, pixel by pixel and line by line.
// Visible: x 0-159, y 0-119. The rest of the line and of the frame is the pause in
// which hsync and vsync tell the monitor to start a new line and a new frame.
module vga_sync (
  input  clk,
  output reg [7:0] x,          // 0-199
  output reg [6:0] y,          // 0-124
  output hsync, vsync, visible
);
  initial begin x = 0; y = 0; end
  always @(posedge clk)
    if (x == 199) begin
      x <= 0;
      y <= (y == 124) ? 0 : y + 1;
    end else
      x <= x + 1;

  assign visible = (x < 160) && (y < 120);
  assign hsync = ~(x >= 168 && x < 184);
  assign vsync = ~(y >= 121 && y < 123);
endmodule
