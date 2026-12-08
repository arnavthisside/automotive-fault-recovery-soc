# Dataset Demo User Guide (Windows Native)

## Prerequisites
- Windows 10/11 with **AMD Vivado 2025.2** installed at `vivado.bat`
- **Python 3.12** (`python`)
- Repository mapped to `V:\` (`subst V: "<repo-root>"`)

## Quick-Start Commands (Windows `.bat` Launchers)

1. **`SETUP_DATASET_DEMO.bat`** — Installs Python dependencies (`fastapi`, `uvicorn`, `pandas`, `scipy`, `websockets`, `pytest`, `matplotlib`, `requests`, `httpx`), downloads/verifies ESOGU-ML5EV and Technion datasets, exports all 5 processed profiles, and builds `Automotive_Dataset_Demo.xpr`.
2. **`RUN_DATASET_SIMULATION.bat`** — Runs batch `tb_dataset_replay` in Vivado XSim, saves `results/dataset_demo/dataset_replay_results.csv`, and generates PNG plots in `results/dataset_demo/`.
3. **`START_LIVE_DASHBOARD.bat`** — Starts FastAPI + Uvicorn on `http://127.0.0.1:8095` connected to live Vivado XSim and opens the browser dashboard.
4. **`OPEN_DATASET_VIVADO.bat`** — Opens `Automotive_Dataset_Demo.xpr` in Vivado GUI for waveform inspection with `vivado/waveforms/12_dataset_replay.wcfg`.
5. **`RUN_DATASET_VERIFICATION.bat`** — Executes `pytest dashboard/tests/test_dataset_demo.py -v`.
