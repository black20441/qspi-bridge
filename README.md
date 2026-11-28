# QSPI Bridge

Synthesizable QSPI bridge RTL for moving data and events between a RISC-V CPU and an ASIC. The bridge contains a QSPI slave path (CPU to ASIC) and a QSPI master path (ASIC to CPU), including FIFOs, synchronization, framing, timestamping, and reset handling.

## Repository Layout

- `rtl/` - synthesizable Verilog RTL and shared parameter header
  - `qspi_bridge.v` is the top-level module
  - `bridge_defs.vh` defines shared widths, depths, and constants
- `testbench/` - directed and seeded random SystemVerilog testbench for the full bridge
- `FPGA Test/` - synthesizable on-FPGA loopback test driver and wrapper

## Quick Start

The RTL is intended to be simulated with any Verilog/SystemVerilog simulator. Compile the shared header first, then the RTL sources, and finally the testbench.

For example, with Icarus Verilog:

```powershell
iverilog -g2012 -Irtl -o build/sim.vvp rtl/*.v testbench/tb_qspi_bridge.sv
vvp build/sim.vvp
```

The source comments reference supporting interface and architecture documents that are not included in this snapshot.

## License

This project is licensed under the MIT License. See `LICENSE` for details.
