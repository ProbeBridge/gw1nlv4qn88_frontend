# GW1N-LV4 JTAG Programming Sources

Downloaded/checked from the official Gowin documentation database on 2026-06-29:
https://www.gowinsemi.com/en/support/database/

Files used for GW1N-LV4 JTAG/SVF/OpenOCD programming work:

- `UG290E_Gowin_FPGA_Programming_Configuration_User_Guide.pdf`
  - Present before this update.
  - Version in file: `UG290-2.9E, 01/16/2026`.
  - Use: device programming/configuration flow, JTAG IDCODE table, JTAG constraints.

- `SUG502E_Gowin_Programmer_User_Guide.pdf`
  - Added in this update.
  - Source: `https://cdn.gowinsemi.com.cn/SUG502E.pdf`.
  - Version in file: `SUG502-2.5E, 03/09/2026`.
  - Use: Gowin Programmer operation and SVF generation flow.
  - Note: the database table currently lists `SUG502 2.5.1E, 17/06/2026` at document id `1881`, but the login-gated download endpoint redirects to `/en/member/` without Chrome's logged-in session. The public official CDN URL above provides `2.5E`.

- `TN653E_Gowin_FPGA_Products_JTAG_Programming_and_Configuration_Guide.pdf`
  - Added in this update.
  - Source: `https://cdn.gowinsemi.com.cn/TN653E.pdf`.
  - Version in file: `TN653-1.07E, 11/18/2019`.
  - Use: low-level JTAG programming/configuration command sequence reference.

- `UG105E_GW1N-4_Pinout.pdf` and `UG105-1.8.5E_GW1N-4 Pinout.xlsx`
  - Present before this update.
  - Use: package pin names for GW1N-4/LV4 JTAG pins and optional control/status pins.

Matching extracted text files are kept under `download/text/` when available so scripts and agents can search the documents without loading PDFs.
