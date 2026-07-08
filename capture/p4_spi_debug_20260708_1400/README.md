P4 FPGA SPI debug capture, 2026-07-08 14:00 CST

Purpose:
- Verify whether P4 IO6/CS activity reaches FPGA_IO4/CS_OUT on LA5016 CH0.

P4 mapping under test:
- IO6 = CS
- IO8 = SCK
- IO5 = MOSI
- IO4 = MISO
- IO7 = IRQ

LA5016 mapping:
- CH0 = FPGA_IO4 cs_out
- CH1 = FPGA_IO7 sck_out
- CH2 = FPGA_IO9 mosi_out
- CH3 = FPGA_IO11 miso_out
- CH4 = FPGA_IO15 irq_out

Firmware changes verified before capture:
- `gpio-pulse` directly toggles P4 CS/SCK/MOSI as GPIO, bypassing the SPI peripheral.
- `gpio-set` holds P4 CS/SCK/MOSI at static levels.
- `status` reports P4-side GPIO levels.
- SPI bus config now initializes unused data2..data7/quad pins as -1, removing the earlier GPIO0 conflict warning.

Results:
- `gpio-pulse --cycles 256 --delay-us 20` completed and P4 status reported CS idle high.
- CH0 falling-edge trigger did not fire for `gpio_pulse_ch0_fall`.
- `gpio-set --cs 1` followed by CH0 falling-edge trigger and `gpio-set --cs 0` completed.
- P4 status reported CS low after `gpio-set --cs 0`, then CS high after `gpio-set --cs 1`.
- CH0 falling-edge trigger still did not fire for `gpio_set_cs_fall`.

Conclusion:
- P4 firmware can drive and read back IO6/CS.
- The LA-visible FPGA_IO4/CS_OUT path did not observe P4 IO6 going low.
- Remaining debug target is board/FPGA path: FPGA bitstream loaded, FPGA pin3 input from P4 IO6, FPGA pin4 mirror output to LA CH0, or physical wiring.
