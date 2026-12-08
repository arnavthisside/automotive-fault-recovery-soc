#!/usr/bin/env bash
set -euo pipefail

TOOLS_DIR="$HOME/.local/tools"
mkdir -p "$TOOLS_DIR"

echo "=== [1/3] Checking OSS CAD Suite ==="
if [ ! -x "$TOOLS_DIR/oss-cad-suite/bin/verilator" ]; then
    OSS_URL=$(python3 -c "
import json, urllib.request
data = json.loads(urllib.request.urlopen('https://api.github.com/repos/YosysHQ/oss-cad-suite-build/releases/latest').read())
for a in data['assets']:
    if 'linux-x64' in a['name'] and a['name'].endswith('.tgz'):
        print(a['browser_download_url'])
        break
")
    echo "Downloading $OSS_URL ..."
    curl -fL --progress-bar "$OSS_URL" -o /tmp/oss-cad-suite.tgz
    echo "Extracting OSS CAD Suite..."
    tar -xzf /tmp/oss-cad-suite.tgz -C "$TOOLS_DIR"
    rm -f /tmp/oss-cad-suite.tgz
else
    echo "OSS CAD Suite already installed."
fi

echo "=== [2/3] Checking xPack RISC-V GCC ==="
if ! ls "$TOOLS_DIR"/xpack-riscv-none-elf-gcc-*/bin/riscv-none-elf-gcc >/dev/null 2>&1; then
    RISCV_URL=$(python3 -c "
import json, urllib.request
data = json.loads(urllib.request.urlopen('https://api.github.com/repos/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/latest').read())
for a in data['assets']:
    if 'linux-x64.tar.gz' in a['name']:
        print(a['browser_download_url'])
        break
")
    echo "Downloading $RISCV_URL ..."
    curl -fL --progress-bar "$RISCV_URL" -o /tmp/xpack-riscv.tar.gz
    echo "Extracting xPack RISC-V GCC..."
    tar -xzf /tmp/xpack-riscv.tar.gz -C "$TOOLS_DIR"
    rm -f /tmp/xpack-riscv.tar.gz
else
    echo "xPack RISC-V GCC already installed."
fi

echo "=== [3/3] Checking Python venv ==="
VENV_DIR="$HOME/.local/venv-coe"
if [ ! -d "$VENV_DIR" ]; then
    # Ubuntu 24.04 may lack python3-venv; try venv first, fallback to virtualenv/uv/get-pip
    if python3 -m venv "$VENV_DIR" 2>/dev/null; then
        echo "Created venv with python3 -m venv"
    else
        echo "python3 -m venv unavailable, bootstrapping with get-pip/virtualenv..."
        rm -rf "$VENV_DIR"
        curl -fsSL https://bootstrap.pypa.io/get-pip.py -o /tmp/get-pip.py
        python3 /tmp/get-pip.py --user --break-system-packages
        python3 -m pip install --user --break-system-packages virtualenv
        python3 -m virtualenv "$VENV_DIR"
        rm -f /tmp/get-pip.py
    fi
fi

"$VENV_DIR/bin/pip" install --upgrade pip
"$VENV_DIR/bin/pip" install cocotb pytest pyyaml pandas matplotlib fastapi uvicorn pyserial httpx

echo "=== Tool Versions ==="
export PATH="$TOOLS_DIR/oss-cad-suite/bin:$(echo $TOOLS_DIR/xpack-riscv-none-elf-gcc-*/bin):$VENV_DIR/bin:$PATH"
verilator --version
iverilog -V | head -n 1
yosys -V
sby --version 2>&1 || true
riscv-none-elf-gcc --version | head -n 1
python3 --version
cocotb-config --version
echo "INSTALL_COMPLETE"
