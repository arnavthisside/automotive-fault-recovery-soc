#!/usr/bin/env bash
export TOOLS_DIR="$HOME/.local/tools"
export RISCV_BIN=$(echo "$TOOLS_DIR"/xpack-riscv-none-elf-gcc-*/bin)
export PATH="$TOOLS_DIR/oss-cad-suite/bin:$RISCV_BIN:$HOME/.local/venv-coe/bin:$PATH"
