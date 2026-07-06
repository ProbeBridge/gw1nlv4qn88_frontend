# FPGA Bridge Protocol v1

This protocol is split into two layers:

- SPI FIFO transport: byte-stream movement between ESP32-P4 and FPGA.
- Framed bridge protocol: extensible commands for CMSIS-DAP, SWD, JTAG, and future bridge engines.

The transport should stay simple. All protocol semantics live in framed payloads so the same command layer can run over SPI, QSPI, PARLIO, USB, or another byte stream later.

## 1. Transport Layer

The current SPI slave exposes two FPGA-side FIFOs:

- Host to FPGA RX FIFO: 2048 bytes.
- FPGA to host TX FIFO: 2048 bytes.

Existing SPI opcodes:

| Opcode | Name | Direction | Payload |
| --- | --- | --- | --- |
| `0x05` | `SPI_STATUS8` | FPGA to host | 8 status bytes |
| `0x11` | `SPI_HOST_TO_FPGA` | Host pushes bytes to FPGA ingress stream | `len_le16`, then bytes |
| `0x12` | `SPI_FPGA_TO_HOST` | Host pulls bytes from FPGA egress stream | `len_le16`, one dummy byte, then bytes |

`SPI_STATUS8` bytes:

| Byte | Meaning |
| --- | --- |
| 0 | Magic `0xa5` |
| 1 | Flags: bit0 RX full, bit1 TX empty, bit2 RX overflow sticky, bit3 TX underflow sticky |
| 2..3 | RX FIFO free bytes, little endian |
| 4..5 | TX FIFO readable bytes, little endian |
| 6 | Sticky error summary |
| 7 | Transport version, currently `0x01` |

Host flow control rules:

1. Before `SPI_HOST_TO_FPGA`, read status and require `rx_free >= write_len`.
2. Before reading a complete response, require `tx_level >= needed_len`.
3. To read a framed response with unknown payload length, first read 16 bytes of header, parse `payload_len`, then wait until `tx_level >= payload_len` before reading the payload.
4. Never intentionally over-read TX FIFO. A TX underflow is a transport bug and should force host resync.
5. FPGA protocol engines should write a complete response frame only when TX FIFO has enough free space for that whole frame.

## 2. Frame Format

All multi-byte fields are little endian.

Frame header size is fixed at 16 bytes for v1.

| Offset | Size | Field | Description |
| --- | ---: | --- | --- |
| 0 | 1 | `magic0` | `0x46` (`F`) |
| 1 | 1 | `magic1` | `0x42` (`B`) |
| 2 | 1 | `version` | `0x01` |
| 3 | 1 | `header_len` | `0x10` |
| 4 | 1 | `proto_id` | Protocol namespace |
| 5 | 1 | `msg_id` | Message inside protocol namespace |
| 6 | 1 | `flags` | Frame flags |
| 7 | 1 | `status` | Request: `0`; response: status code |
| 8 | 2 | `seq` | Host-assigned sequence number, echoed in response |
| 10 | 2 | `payload_len` | Number of payload bytes after header |
| 12 | 2 | `crc16` | CRC16-CCITT over payload when `flags[0]=1`, else `0` |
| 14 | 2 | `timeout_ms` | Request timeout hint; `0` means default |

Frame flags:

| Bit | Name | Meaning |
| ---: | --- | --- |
| 0 | `CRC16_VALID` | `crc16` field is valid |
| 1 | `RESP_REQUIRED` | FPGA must send a response frame |
| 2 | `MORE` | More fragments follow with the same `seq` and protocol |
| 3 | `END` | Last fragment of a fragmented command |
| 4 | `ASYNC_EVENT` | FPGA-originated event, not a direct response |
| 5 | `ABORT_ON_ERROR` | Stop remaining batch records on first protocol error |
| 6 | reserved | Must be zero |
| 7 | `VENDOR` | Vendor/private extension frame |

Initial implementation policy:

- Require `magic0/magic1/version/header_len` to match.
- Accept frames up to `max_frame_bytes` reported by `CTRL.HELLO`.
- Start with `max_frame_bytes = 1024`, including header.
- Support fragmentation later; v1 parser may reject `MORE/END` until implemented.
- Response frames echo `proto_id`, `msg_id`, `seq`, and relevant flags.

## 3. Status Codes

Common response status codes:

| Code | Name | Meaning |
| ---: | --- | --- |
| `0x00` | `OK` | Command accepted/completed |
| `0x01` | `BAD_FRAME` | Header, length, or framing error |
| `0x02` | `CRC_ERROR` | Payload CRC mismatch |
| `0x03` | `UNSUPPORTED_PROTO` | `proto_id` not implemented |
| `0x04` | `UNSUPPORTED_MSG` | `msg_id` not implemented |
| `0x05` | `BAD_PAYLOAD` | Payload format invalid |
| `0x06` | `BUSY` | Engine cannot accept command now |
| `0x07` | `TIMEOUT` | Command timed out |
| `0x08` | `TARGET_FAULT` | Target protocol error, e.g. SWD FAULT |
| `0x09` | `FIFO_ERROR` | TX/RX FIFO overflow/underflow affected command |
| `0x0a` | `ABORTED` | Command was cancelled |
| `0x80..0xff` | protocol-specific | Defined by each protocol namespace |

## 4. Protocol Namespaces

| `proto_id` | Name | Purpose |
| ---: | --- | --- |
| `0x00` | `CTRL` | Discovery, reset, status, configuration |
| `0x01` | `DAP_CMSIS` | Raw CMSIS-DAP command/response payloads |
| `0x02` | `SWD_NATIVE` | Compact FPGA-native SWD batch commands |
| `0x03` | `JTAG_NATIVE` | Compact FPGA-native JTAG batch commands |
| `0x04` | `WIRE_BATCH` | Generic wire-level bridge records |
| `0x10..0x3f` | reserved standard | Future SPI master, I2C, UART, MDIO, 1-wire, etc. |
| `0x80..0xff` | vendor/private | Board- or product-specific extensions |

The first useful implementation should support `CTRL` and `DAP_CMSIS`. Native SWD/JTAG can be added after the frame parser and DAP wrapper are verified.

## 5. CTRL Namespace

`proto_id = 0x00`.

| `msg_id` | Name | Request Payload | Response Payload |
| ---: | --- | --- | --- |
| `0x01` | `HELLO` | empty | capability block |
| `0x02` | `GET_STATUS` | empty | runtime status block |
| `0x03` | `SET_PARAM` | TLV parameters | TLV accepted values |
| `0x04` | `FLUSH` | `u8 mask` | empty |
| `0x05` | `ABORT` | `u16 seq_or_ffff` | empty |
| `0x06` | `PING` | arbitrary bytes | same bytes |

`HELLO` response payload:

| Offset | Size | Field |
| --- | ---: | --- |
| 0 | 1 | `min_version` |
| 1 | 1 | `max_version` |
| 2 | 2 | `max_frame_bytes` |
| 4 | 2 | `rx_fifo_bytes` |
| 6 | 2 | `tx_fifo_bytes` |
| 8 | 4 | `feature_flags` |
| 12 | 4 | `proto_bitmap_lo` |
| 16 | 4 | `proto_bitmap_hi` |
| 20 | 4 | `build_id` |

Feature flags:

| Bit | Name |
| ---: | --- |
| 0 | CRC16 supported |
| 1 | fragmented frames supported |
| 2 | async events supported |
| 3 | CMSIS-DAP raw wrapper supported |
| 4 | SWD native supported |
| 5 | JTAG native supported |
| 6 | generic wire batch supported |

`FLUSH` mask:

| Bit | Meaning |
| ---: | --- |
| 0 | Clear host-to-FPGA parser state |
| 1 | Clear FPGA-to-host response queue |
| 2 | Reset SWD/JTAG engines |
| 3 | Clear sticky transport errors |

## 6. DAP_CMSIS Namespace

`proto_id = 0x01`.

This namespace carries raw CMSIS-DAP command packets inside the bridge frame. It is the compatibility path for host software that already emits `DAP_Transfer`, `DAP_TransferBlock`, `DAP_SWD_Sequence`, `DAP_JTAG_Sequence`, or `DAP_SWJ_Sequence` payloads.

| `msg_id` | Name | Payload |
| ---: | --- | --- |
| `0x01` | `DAP_COMMAND` | Raw CMSIS-DAP command bytes |

Request payload:

```text
u8  dap_cmd
u8  dap_payload[]
```

Response payload:

```text
u8  dap_cmd_echo_or_response_id
u8  dap_response_payload[]
```

Rules:

- FPGA does not reinterpret frame `seq` as CMSIS-DAP packet ID; it only echoes bridge `seq`.
- CMSIS-DAP command semantics stay inside the payload.
- Large DAP transfers should be split by the ESP32-P4 so each bridge frame is within `max_frame_bytes`.
- This path is preferred for first SWD/JTAG compatibility because it can preserve existing DAP host-side code.

## 7. Native Batch Record Format

`SWD_NATIVE`, `JTAG_NATIVE`, and `WIRE_BATCH` use the same record envelope.

Request record:

| Offset | Size | Field |
| --- | ---: | --- |
| 0 | 1 | `op` |
| 1 | 1 | `flags` |
| 2 | 2 | `len` |
| 4 | `len` | `data` |

Response record:

| Offset | Size | Field |
| --- | ---: | --- |
| 0 | 1 | `op` |
| 1 | 1 | `status` |
| 2 | 2 | `len` |
| 4 | `len` | `data` |

Records are executed in order. If frame flag `ABORT_ON_ERROR` is set, the engine stops at the first non-OK record status and returns records completed so far plus the failing record.

## 8. SWD_NATIVE Namespace

`proto_id = 0x02`, `msg_id = 0x01` for `SWD_BATCH`.

SWD request records:

| `op` | Name | Request Data | Response Data |
| ---: | --- | --- | --- |
| `0x01` | `LINE_RESET` | `u16 cycles` | empty |
| `0x02` | `SWJ_SEQUENCE` | `u16 bit_count`, bit-packed output bits | empty |
| `0x10` | `TRANSFER` | `u8 request`, optional `u32 write_data` | `u8 ack`, optional `u32 read_data` |
| `0x11` | `TRANSFER_BLOCK` | `u8 request`, `u16 count`, optional write words | `u8 final_ack`, optional read words |
| `0x12` | `IDLE_CYCLES` | `u16 cycles` | empty |
| `0x13` | `CLEAR_STICKY` | empty | empty |

SWD bit ordering:

- Packed sequence bits are LSB-first within each byte.
- SWD data words are little endian.
- SWD `request` uses the standard APnDP/RnW/A2/A3/parity/stop/park layout.

## 9. JTAG_NATIVE Namespace

`proto_id = 0x03`, `msg_id = 0x01` for `JTAG_BATCH`.

JTAG request records:

| `op` | Name | Request Data | Response Data |
| ---: | --- | --- | --- |
| `0x01` | `TAP_RESET` | `u16 tck_cycles_with_tms_high` | empty |
| `0x02` | `TMS_SEQUENCE` | `u16 bit_count`, bit-packed TMS bits | empty |
| `0x03` | `SHIFT` | `u16 bit_count`, `u8 shift_flags`, TDI bytes | optional TDO bytes |
| `0x04` | `RUNTEST` | `u32 tck_cycles` | empty |
| `0x05` | `SET_PARAM` | TLV parameters | TLV accepted values |

`SHIFT` flags:

| Bit | Meaning |
| ---: | --- |
| 0 | Capture TDO |
| 1 | This is IR scan; otherwise DR scan |
| 2 | Exit to idle after scan |
| 3 | Last bit drives TMS high |

JTAG packed bits are LSB-first within each byte.

## 10. WIRE_BATCH Namespace

`proto_id = 0x04`, `msg_id = 0x01` for `WIRE_BATCH`.

This is the generic escape hatch for protocols that do not justify a native engine yet.

Suggested records:

| `op` | Name | Purpose |
| ---: | --- | --- |
| `0x01` | `SET_PINS` | Drive named output pins high/low/Hi-Z |
| `0x02` | `SAMPLE_PINS` | Return current input pin bitmap |
| `0x03` | `BIT_SEQUENCE` | Clock out packed bits and optionally sample packed bits |
| `0x04` | `DELAY` | Delay in cycles or microseconds |
| `0x05` | `SET_CLOCK` | Configure generic sequence clock |

Future protocol bridges such as SPI master, I2C, UART, MDIO, and 1-wire can either use `WIRE_BATCH` first or receive a dedicated `proto_id` later.

## 11. Initial Implementation Order

1. Keep the current SPI FIFO transport and status command.
2. Add a sys_clk-domain frame parser reading RX FIFO.
3. Add a TX frame writer with complete-frame space check.
4. Implement `CTRL.HELLO`, `CTRL.PING`, `CTRL.FLUSH`.
5. Implement `DAP_CMSIS.DAP_COMMAND` as a loopback/stub first.
6. Add SWD engine and support CMSIS-DAP `DAP_Transfer`.
7. Add JTAG sequence/scan engine.
8. Add native SWD/JTAG batch paths after CMSIS-DAP compatibility is proven.

Each step needs module-level simulation and LV4 PR verification before moving to the next step.
