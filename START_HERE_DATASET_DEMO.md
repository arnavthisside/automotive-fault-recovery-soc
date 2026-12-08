# START HERE — Real-World Automotive Dataset Live RTL Demo

Welcome to the real-world dataset extension of **Digital Design of SoC for Real-Time Automotive Monitoring, Fault Detection and Recovery with RISC-V Embedded Control** (`feature/real-world-dataset-demo`).

## 5-Second Launch Guide

| Task | Double-Click / Run | Output |
| :--- | :--- | :--- |
| **1. First-Time Setup** | `SETUP_DATASET_DEMO.bat` | Installs Python packages, verifies ESOGU & Technion datasets, builds `Automotive_Dataset_Demo.xpr` |
| **2. Start Live Web Dashboard** | `START_LIVE_DASHBOARD.bat` | Launches Vivado XSim + FastAPI/WebSocket dashboard at `http://127.0.0.1:8095` |
| **3. Run Batch RTL Replay & Plots** | `RUN_DATASET_SIMULATION.bat` | Runs `tb_dataset_replay` (11/11 checks) and updates plots in `results/dataset_demo/` |
| **4. Open Vivado GUI Waveforms** | `OPEN_DATASET_VIVADO.bat` | Opens `Automotive_Dataset_Demo.xpr` with `vivado/waveforms/12_dataset_replay.wcfg` |
| **5. Run Automated Tests** | `RUN_DATASET_VERIFICATION.bat` | Runs `pytest dashboard/tests/test_dataset_demo.py -v` |

## Key Documentation
- [Dataset Analysis](docs/DATASET_ANALYSIS.md)
- [Signal Mapping & Provenance](docs/DATASET_SIGNAL_MAPPING.md)
- [Architecture Overview](docs/REAL_WORLD_DEMO_ARCHITECTURE.md)
- [Live Dashboard Guide](docs/LIVE_DASHBOARD_GUIDE.md)
- [Verification Report](docs/VERIFICATION_REPORT.md)
- [Presentation Script](docs/PRESENTATION_DEMO_SCRIPT.md)
