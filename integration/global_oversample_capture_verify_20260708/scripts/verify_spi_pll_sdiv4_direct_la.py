#!/usr/bin/env python3
"""Compatibility entry point for SDIV=4 direct PLL verification.

The implementation lives in verify_spi_pll_sdiv4_direct_dslogic.py for
backward compatibility with existing reports. New commands should use this
analyzer-neutral filename.
"""

from verify_spi_pll_sdiv4_direct_dslogic import main


if __name__ == "__main__":
    raise SystemExit(main())
