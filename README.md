<div align="center">

# AXI4-Lite Master & Slave in Verilog

**A clean, fully verified implementation of the AMBA AXI4-Lite bus protocol**

![Verilog](https://img.shields.io/badge/Verilog-2001-1f6feb?style=flat-square)
![Simulator](https://img.shields.io/badge/Simulator-Icarus%20Verilog-8957e5?style=flat-square)
![Tests](https://img.shields.io/badge/Checks-45%20passing-2ea043?style=flat-square)
![Protocol](https://img.shields.io/badge/Protocol-AMBA%20AXI4--Lite-d29922?style=flat-square)
![Status](https://img.shields.io/badge/Verified-Simulation-lightgrey?style=flat-square)

[Overview](#-overview) · [Architecture](#-architecture) · [How it works](#-how-it-works) · [Verification](#-verification) · [Quick start](#-quick-start) · [Limitations](#-limitations)

</div>

---

## 📖 Overview

This project implements both sides of an **AXI4-Lite** connection in synthesizable-style Verilog-2001:

| Block | What it is |
|---|---|
| 🟦 **Slave** | A memory-mapped peripheral with four 32-bit registers, byte-lane write strobes and `SLVERR` error responses. |
| 🟧 **Master** | A finite state machine that converts a simple *start / done* command into a complete five-channel AXI4-Lite transaction. |
| 🟩 **Top** | Wires the master to the slave so the whole system can be tested end to end. |

**Why AXI4-Lite?** It is the simplified subset of Arm's AMBA AXI protocol used for **control and status registers** in SoC and FPGA designs. For example, AMD/Xilinx IP such as AXI GPIO, AXI Timer and AXI UART Lite expose AXI4-Lite slave ports. It contains the ideas shared by every AXI variant (independent channels, VALID/READY handshakes, response codes, byte strobes) without bursts, IDs or out-of-order transfers, which makes it ideal for learning and for verifying properly.

### ✨ Highlights

- ✅ All **five channels**: AW, W, B, AR, R, each with VALID/READY handshaking
- ✅ **Byte-wise writes** using `WSTRB`
- ✅ **Error responses**: out-of-range access returns `SLVERR` and leaves state untouched
- ✅ **Back-pressure**: slave refuses new work until the previous response is taken
- ✅ Master copes with **address and data accepted on different cycles**
- ✅ Registered outputs, synchronous active-low reset, parameterised widths
- ✅ **3 self-checking testbenches, 45 checks**, a delay-configurable slave model and a cycle-by-cycle protocol checker
- ✅ **Mutation-tested**: deliberately injected master bugs are caught

---

## 🏗 Architecture

```mermaid
flowchart LR
    U["User / Testbench<br/>wr_start, rd_start<br/>addr, wdata, wstrb"] -->|command| M
    M -->|"busy, done<br/>rdata, resp"| U

    subgraph TOP["axi4_lite_top"]
        M["axi4_lite_master<br/>(FSM)"]
        S["axi4_lite_slave<br/>(4 x 32-bit registers)"]
        M -- "AW: AWADDR / AWVALID / AWREADY" --> S
        M -- "W: WDATA, WSTRB / WVALID / WREADY" --> S
        S -- "B: BRESP / BVALID / BREADY" --> M
        M -- "AR: ARADDR / ARVALID / ARREADY" --> S
        S -- "R: RDATA, RRESP / RVALID / RREADY" --> M
    end
```

### The five channels

| Channel | Signals | Direction | Purpose |
|---|---|---|---|
| **AW** Write address | `AWADDR` `AWVALID` `AWREADY` | master → slave | where to write |
| **W** Write data | `WDATA` `WSTRB` `WVALID` `WREADY` | master → slave | what to write, and which bytes |
| **B** Write response | `BRESP` `BVALID` `BREADY` | slave → master | did the write succeed? |
| **AR** Read address | `ARADDR` `ARVALID` `ARREADY` | master → slave | where to read |
| **R** Read data | `RDATA` `RRESP` `RVALID` `RREADY` | slave → master | the data, and success status |

> **The handshake rule.** A transfer happens on the clock edge where `VALID` **and** `READY` are both `1`. The sender raises `VALID` when its information is ready and must hold it, with the payload stable, until the handshake completes. The receiver raises `READY` when it can accept.

### Register map

| Byte address | Register | Access |
|:---:|:---:|:---:|
| `0x00` | `reg0` | R/W |
| `0x04` | `reg1` | R/W |
| `0x08` | `reg2` | R/W |
| `0x0C` | `reg3` | R/W |
| anything else | — | write ignored · read returns `0` · response `SLVERR` (`2'b10`) |

Registers are word-aligned: `ADDR[3:2]` selects the register, and any address with a bit set above bit 3 is out of range.

### Repository structure

```
axi4_lite_project/
├── rtl/
│   ├── axi4_lite_slave.v        # register-file slave
│   ├── axi4_lite_master.v       # FSM master with user command interface
│   └── axi4_lite_top.v          # master + slave integration
├── testbench/
│   ├── tb_axi4_lite_slave.v     # slave unit test
│   ├── tb_axi4_lite_master.v    # master unit test (slave model + protocol checker)
│   └── tb_axi4_lite_top.v       # system test
└──README.md
```

---

## ⚙️ How it works

### Master user interface

| Signal | Dir | Description |
|---|:---:|---|
| `wr_start` / `rd_start` | in | 1-cycle pulse to start a write / read (ignored while `busy`) |
| `addr`, `wdata`, `wstrb` | in | transaction information, sampled on the start pulse |
| `busy` | out | a transaction is in progress |
| `done` | out | 1-cycle pulse when the transaction has finished |
| `rdata`, `resp` | out | read data and AXI response (`00` OKAY, `10` SLVERR), valid when `done` is high |

### Master state machine

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> WRITE: wr_start
    WRITE --> WRESP: AW and W both accepted
    WRESP --> IDLE: B handshake (done)
    IDLE --> READ_ADDR: rd_start
    READ_ADDR --> READ_DATA: AR handshake
    READ_DATA --> IDLE: R handshake (done)
```

| State | Master behaviour |
|---|---|
| `IDLE` | Waits for a start pulse; copies address/data into its own registers and raises the VALID signals. |
| `WRITE` | Holds `AWVALID`/`WVALID` until each is accepted (independently), then raises `BREADY`. |
| `WRESP` | Waits for `BVALID`, stores `BRESP`, pulses `done`. |
| `READ_ADDR` | Holds `ARVALID` until accepted, then raises `RREADY`. |
| `READ_DATA` | Waits for `RVALID`, stores `RDATA`/`RRESP`, pulses `done`. |

### Slave behaviour

- **Write:** `AWREADY` and `WREADY` pulse together for one cycle when both `AWVALID` and `WVALID` are present and no response is pending. On the handshake the slave updates the selected bytes and holds `BVALID` until `BREADY`.
- **Read:** `ARREADY` pulses when `ARVALID` is present and no read data is pending. On the handshake the slave loads `RDATA`/`RRESP` and holds `RVALID` until `RREADY`.
- **No FSM needed:** each channel is controlled by a couple of flip-flops, which keeps the logic small and easy to verify.

### Sequence of a write followed by a read

```mermaid
sequenceDiagram
    participant U as User
    participant M as Master
    participant S as Slave
    U->>M: wr_start, addr=0x00, wdata=0xDEADBEEF
    M->>S: AWVALID + WVALID (address and data)
    S-->>M: AWREADY + WREADY (handshake)
    Note over S: reg0 <= 0xDEADBEEF
    S-->>M: BVALID, BRESP = OKAY
    M-->>U: done, resp = 00
    U->>M: rd_start, addr=0x00
    M->>S: ARVALID (address)
    S-->>M: ARREADY (handshake)
    S-->>M: RVALID, RDATA = 0xDEADBEEF
    M-->>U: done, rdata = 0xDEADBEEF
```

<details>
<summary><b>📈 Real simulation trace (cycle by cycle)</b></summary>

<br>

Values come from an actual run: write `0xDEADBEEF` to `0x00`, then read it back. `V` = VALID, `R` = READY.

**Write**

| Cycle | Master state | AWV/AWR | WV/WR | BV/BR | What happens |
|:---:|:---:|:---:|:---:|:---:|---|
| 2 | IDLE | 0/0 | 0/0 | 0/0 | `wr_start` is high |
| 3 | WRITE | 1/0 | 1/0 | 0/0 | master offers address and data |
| 4 | WRITE | 1/1 | 1/1 | 0/0 | slave ready, AW and W handshakes complete |
| 5 | WRESP | 0/0 | 0/0 | 1/1 | `reg0` = `DEADBEEF`, B handshake completes |
| 6 | IDLE | 0/0 | 0/0 | 0/0 | `done` pulses, `busy` low |

**Read**

| Cycle | Master state | ARV/ARR | RV/RR | What happens |
|:---:|:---:|:---:|:---:|---|
| 9 | IDLE | 0/0 | 0/0 | `rd_start` is high |
| 10 | READ_ADDR | 1/0 | 0/0 | master offers read address |
| 11 | READ_ADDR | 1/1 | 0/0 | AR handshake completes |
| 12 | READ_DATA | 0/0 | 1/1 | slave returns `DEADBEEF`, R handshake completes |
| 13 | IDLE | 0/0 | 0/0 | `done` pulses, `rdata = DEADBEEF`, `resp = 00` |

With this slave, both a read and a write take **4 clock cycles** from start to `done`.

</details>

---

## 🧪 Verification

| Testbench | Checks | What it covers |
|---|:---:|---|
| `tb_axi4_lite_slave` | 8 | reset state, write/read of every register, byte strobes, `SLVERR` on out-of-range write and read |
| `tb_axi4_lite_master` | 13 | master against a behavioural slave model: AW before W, W before AW, slow B, slow AR/R, `SLVERR` on write and read, start ignored while busy, back-to-back transactions with varying delays, idle outputs in/after reset |
| `tb_axi4_lite_top` | 24 | integrated system: reset values, all registers, byte strobes, error responses, back-to-back traffic |

**Master testbench extras**

- 🔍 **Configurable slave model**: per-channel delays and response codes, so the master meets situations the real slave never produces.
- 🛡 **Protocol checker** (runs every clock): VALID must stay high with stable payload until READY, and `done` must be a single-cycle pulse.
- 🧬 **Mutation tested**: bugs were deliberately injected into the master and the testbench flagged each one.

| Injected bug | Detected |
|---|:---:|
| Master ignores W and moves on after AW only | ✅ |
| Master drops `AWVALID` before `AWREADY` | ✅ |
| Master discards `BRESP` | ✅ |

---

## 🚀 Quick start

**Requirements:** [Icarus Verilog](https://steveicarus.github.io/iverilog/) and, optionally, [GTKWave](https://gtkwave.sourceforge.net/).

```bash
# Ubuntu / Debian
sudo apt install iverilog gtkwave
```

```bash
make            # run all three testbenches
make master     # master unit test
make slave      # slave unit test
make top        # system test
make wave       # open the system-test waveform in GTKWave
make clean      # remove build files
```

Each test ends with:

```
ALL TESTS PASSED
```

<details>
<summary><b>Without <code>make</code> (Windows)</b></summary>

```bash
mkdir build
iverilog -o build/sim_top rtl/axi4_lite_slave.v rtl/axi4_lite_master.v rtl/axi4_lite_top.v tb/tb_axi4_lite_top.v
cd build
vvp sim_top
```

</details>

**Viewing waveforms:** open `build/axi_top.vcd` in GTKWave and add `AWVALID`, `AWREADY`, `WVALID`, `WREADY`, `BVALID`, `ARVALID`, `ARREADY`, `RVALID` under `tb_axi4_lite_top → dut`. Each handshake appears where VALID and READY are both high.

---

## 🧠 Design decisions

| Decision | Reason |
|---|---|
| Slave waits for **both** `AWVALID` and `WVALID` before accepting | Legal in AXI and lets a write complete in one step without an FSM. The master asserts both together, so there is no deadlock. |
| READY is a **one-cycle pulse** | The master holds VALID, so the handshake completes on the next edge; it also prevents accepting a second transfer too early. |
| Slave blocks new work while `BVALID`/`RVALID` is high | Protects the pending response from being overwritten (back-pressure). |
| Master copies `addr`/`wdata` into internal registers | AXI requires the payload to stay stable until the handshake, but the user may change inputs after the start pulse. |
| `aw_finished` / `w_finished` helper wires | Let the master move on at exactly the right cycle even if AW and W are accepted at different times. |
| `done <= 0` default at the top of the clocked block | Simple, standard way to create a one-cycle pulse. |

---

## ⚠️ Limitations

- Verified by **directed simulation only**; not run through formal tools, commercial AXI verification IP, synthesis or FPGA hardware.
- **One outstanding transaction** per direction (permitted by AXI4-Lite).
- The slave accepts AW and W together rather than independently.
- Optional `AWPROT` / `ARPROT` signals are not implemented.

---

<div align="center">

*If you found this useful, consider giving it a ⭐*

</div>
