# More examples for softfpga

Larger designs, and designs by other people. The small examples for a first lesson are in the
Examples menu of [softfpga](https://senolgulgonul.github.io/softfpga/) itself.

To try one: download its `.v` (or `.sv`) and `.cst` file, choose **Open** in softfpga and select both files,
choose the board and set the **Clock** given below, then Synthesize, Place & Route and Run.

| Example | What it does | Clock | Tab | LUTs / FFs | Author and license |
| ------- | ------------ | ----- | --- | ---------- | ------------------ |
| [picorv32_hello](picorv32_hello) | A RISC-V processor prints "Hello", slow enough to read every bit in the logic analyzer | 1 kHz | UART, 100 baud | 1673 / 649 | [PicoRV32](https://github.com/YosysHQ/picorv32) by Claire Xenia Wolf, ISC |
| [edubos5_cpu123_lab6](edubos5_cpu123_lab6) | A RISC-V CPU from a teaching course runs one instruction every 0.3 s and shows on the LEDs what it does. **Board: Tang Nano 9K** | 1 kHz | board LEDs | 1969 / 653 | Chili.CHIPS, BSD-3-Clause, from [eduBOS5](https://github.com/chili-chips/eduBOS5) |
| [vga_stripes](vga_stripes) | Moving color stripes, 640x480 | 25 MHz | VGA | 73 / 35 | Uri Shaked, Apache-2.0, from the [Tiny Tapeout VGA Playground](https://vga-playground.com/) |
| [xmas_tree](xmas_tree) | A Christmas tree with snow and blinking lights, 640x480 | 25 MHz | VGA | 655 / 95 | Alexander Co Abad, Apache-2.0 |

The board is the softfpga board unless the table says otherwise.

![Christmas tree on the softfpga VGA monitor](xmas_tree/xmas_tree.png)

The Christmas tree does not reach 25 MHz in the browser: the picture is correct, but the snow
falls in slow motion.

## What was changed for softfpga

- **vga_stripes** and **xmas_tree**: a small `top` module connects the Tiny Tapeout pins to the
  softfpga board, and the VGA timing comes from our own `hvsync_generator`.
- **vga_stripes**: the frame counter runs on `clk` and detects the edge of `vsync`. The original
  used `vsync` as a second clock.

- **edubos5_cpu123_lab6**: the three SystemVerilog files of the lab are unchanged, joined into
  one. A `top` module for the Tang Nano 9K and a simple replacement for the Gowin PLL were
  added. The original lab is for the Tang Nano 20K; its explanation is in the
  [lab's README](https://github.com/chili-chips/eduBOS5/tree/main/1.labs/06.CPU123).

## Licenses

Each file names its author and its license at the top or above the part it applies to. The Apache
license text is in [LICENSE-APACHE-2.0.txt](LICENSE-APACHE-2.0.txt). Everything else here is under
the MIT license of softfpga.

## Your own example

Contributions are welcome: a folder with one `.v` or `.sv` and one `.cst` file, your name and a
license at the top of the source file.
