# More examples for softfpga

Larger designs, and designs by other people. The small examples for a first lesson are in the
Examples menu of [softfpga](https://senolgulgonul.github.io/softfpga/) itself.

To try one: download its `.v` (or `.sv`) and `.cst` file, choose **Open** in softfpga and select both files,
choose the board and set the **Clock** given below, then Synthesize, Place & Route and Run.

| Example | What it does | Clock | Tab | LUTs / FFs | Author and license |
| ------- | ------------ | ----- | --- | ---------- | ------------------ |
| [picorv32_hello](picorv32_hello) | A RISC-V processor prints "Hello", slow enough to read every bit in the logic analyzer | 1 kHz | UART, 100 baud | 1673 / 649 | [PicoRV32](https://github.com/YosysHQ/picorv32) by Claire Xenia Wolf, ISC |
| [serv_primes](serv_primes) | SERV, the bit-serial RISC-V CPU: it works on one bit per clock. It says hello and prints the prime numbers up to 1000. **Board: Tang Nano 9K** | 1 MHz | UART, 9600 baud | 2174 / 1291 | [SERV](https://github.com/olofk/serv) by Olof Kindgren, ISC |
| [edubos5_cpu123_lab6](edubos5_cpu123_lab6) | A RISC-V CPU from a teaching course runs one instruction every 0.3 s and shows on the LEDs what it does. **Board: Tang Nano 9K** | 1 kHz | board LEDs | 1969 / 653 | Chili.CHIPS, BSD-3-Clause, from [eduBOS5](https://github.com/chili-chips/eduBOS5) |
| [edubos5_uart](edubos5_uart) | An echo with a 16-byte FIFO, in hardware: what you type comes back; a button pauses it. **Board: Tang Nano 9K** | 25 MHz | UART, 115200 baud | 585 / 382 | Chili.CHIPS, BSD-3-Clause, from [eduBOS5](https://github.com/chili-chips/eduBOS5) |
| [edubos5_flight](edubos5_flight) | A small game without a CPU: fly a ball through the gap of a pipe, with the arrow-up key | 1 MHz | VGA | 451 / 115 | Chili.CHIPS, BSD-3-Clause, from [eduBOS5](https://github.com/chili-chips/eduBOS5) |
| [edubos5_i2s](edubos5_i2s) | A note over I2S: the switches choose the note and the loudness | 1 MHz | Sound | 380 / 284 | Chili.CHIPS, BSD-3-Clause, from [eduBOS5](https://github.com/chili-chips/eduBOS5) |
| [vga_stripes](vga_stripes) | Moving color stripes, 640x480 | 25 MHz | VGA | 73 / 35 | Uri Shaked, Apache-2.0, from the [Tiny Tapeout VGA Playground](https://vga-playground.com/) |
| [xmas_tree](xmas_tree) | A Christmas tree with snow and blinking lights, 640x480 | 25 MHz | VGA | 655 / 95 | Alexander Co Abad, Apache-2.0 |
| [merry_christmas](merry_christmas) | A musical Christmas card: falling snow, and lights that change with every note of "We Wish You a Merry Christmas". Switch sw0 turns it into a New Year card | 1 MHz | VGA | 657 / 78 | Senol Gulgonul, MIT |

The board is the softfpga board unless the table says otherwise.

![Christmas tree on the softfpga VGA monitor](xmas_tree/xmas_tree.png)

The Christmas tree does not reach 25 MHz in the browser: the picture is correct, but the snow
falls in slow motion.

![Christmas card on the softfpga VGA monitor](merry_christmas/merry_christmas.png)

The Christmas card has a smaller picture, 160x120, and runs at full speed with sound.

## What was changed for softfpga

- **vga_stripes** and **xmas_tree**: a small `top` module connects the Tiny Tapeout pins to the
  softfpga board, and the VGA timing comes from our own `hvsync_generator`.
- **vga_stripes**: the frame counter runs on `clk` and detects the edge of `vsync`. The original
  used `vsync` as a second clock.

- **edubos5_cpu123_lab6**: the three SystemVerilog files of the lab are unchanged, joined into
  one. A `top` module for the Tang Nano 9K and a simple replacement for the Gowin PLL were
  added. The original lab is for the Tang Nano 20K; its explanation is in the
  [lab's README](https://github.com/chili-chips/eduBOS5/tree/main/1.labs/06.CPU123).

- **edubos5_uart**: the files of the lab joined into one, with the clock set to 25 MHz (it was
  108 MHz). A `top` module and the same PLL replacement were added.

- **edubos5_flight**: the lab sends its picture to HDMI. Its `hdmi_backend` was replaced by one
  that drives VGA pins, `hdmi_pkg` got a 640x480 mode, and a `board` module connects the pins
  and the keyboard. Three numbers of the game are changed for the smaller
  screen (smaller ball, slower pipe, higher jump). It computes in 640x480, and every 4th pixel
  of every 4th line is shown (160x120), so that it runs at 40 frames per second.

- **edubos5_i2s**: the files of the lab joined into one. The clock is 1 MHz instead of 108 MHz, so
  there are 7812 samples per second instead of 48 214. A `board` module and the same PLL
  replacement were added.

- **serv_primes**: the SERV files are unchanged. The `top` module with the program, the UART and
  the LEDs is ours. SERV itself is tiny; most of the logic here is its 32 registers, which
  a real board keeps in one block RAM.

## Licenses

Each file names its author and its license at the top or above the part it applies to. The Apache
license text is in [LICENSE-APACHE-2.0.txt](LICENSE-APACHE-2.0.txt). Everything else here is under
the MIT license of softfpga.

## Your own example

Contributions are welcome: a folder with one `.v` or `.sv` and one `.cst` file, your name and a
license at the top of the source file.
