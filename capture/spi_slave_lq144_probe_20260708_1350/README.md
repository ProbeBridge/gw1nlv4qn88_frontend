LQ144 SPI probe capture 2026-07-08 13:50 CST

Channel mapping:
- CH0 = FPGA_IO4 cs_out
- CH1 = FPGA_IO7 sck_out
- CH2 = FPGA_IO9 mosi_out
- CH3 = FPGA_IO11 miso_out
- CH4 = FPGA_IO15 irq_out

P4 mapping:
- IO6 = CS
- IO8 = SCK
- IO5 = MOSI
- IO4 = MISO
- IO7 = IRQ

Expected FPGA read:
- read8 addr 0x00000000 should return 0xA5 from spi_slave.v.

Captured result:
- P4 USB bridge executed repeated read8 commands with error=0.
- Returned value stayed 0x00.
- Formal trigger attempt used CH0 falling edge: `-t CH0=f -w`.
- During the trigger attempt, P4 executed 5 read commands and xfer count advanced from 14 to 18.
- The CH0 falling-edge trigger timed out, so no triggered `.sr` file was produced.
- A separate non-triggered LA5016 10 MHz, 2 s window showed no edges on CH0..CH4.
- Static levels: CH0=1, CH1=0, CH2=0, CH3=1, CH4=1.

Evidence:
- sigrok_ch0_fall.err.txt: CH0 falling-edge trigger run stderr; no capture file was produced because no trigger arrived.
- sigrok_ch0_fall.out.txt: CH0 falling-edge trigger run stdout.
- spi_read_id_window.sr: non-triggered static-window sigrok capture.
- spi_read_id_window.dsl: non-triggered static-window DSView capture converted with embedded SPI decoder.
- Decoder mapping in .dsl: clk=CH1, miso=CH3, mosi=CH2, cs=CH0.
