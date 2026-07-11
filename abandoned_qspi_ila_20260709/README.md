# Abandoned QSPI and ILA Work

Date: 2026-07-09

This directory holds code and evidence moved out of the active frontend tree
because QSPI and on-chip ILA paths are no longer part of the near-term resource
budget.

Moved scope:

- QSPI register bridge, QSPI ILA_SYS top, constraints, projects, simulations,
  scripts, and bring-up notes.
- SPI ILA_SYS debug top, constraints, projects, simulations, scripts, and
  bring-up notes.
- Stage-A SPI ILA probe top, constraints, projects, simulations, scripts, docs,
  and associated capture evidence.

Generated Gowin and simulation outputs that were already ignored by git were
moved under `ignored_generated/` and remain ignored.

Active work should continue under:

- `integration/global_oversample_capture_verify_20260708/rtl`
- `integration/global_oversample_capture_verify_20260708/scripts`
- `integration/global_oversample_capture_verify_20260708/docs`

Do not reintroduce these archived QSPI or on-chip ILA paths unless the resource
budget decision changes.
