import csv
import io
import json
import os
import subprocess
import threading
from pathlib import Path
from typing import Optional

from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse, HTMLResponse, StreamingResponse
from pydantic import BaseModel, Field

ROOT_DIR = Path(__file__).resolve().parents[2]
SIM_BIN = Path(os.environ.get("SIM_BRIDGE_BIN", "/tmp/sim_bridge"))
FRONTEND_HTML = ROOT_DIR / "dashboard" / "frontend" / "index.html"
BENCH_JSON = ROOT_DIR / "results" / "benchmarks" / "benchmark_results.json"

app = FastAPI(title="Automotive Fault Recovery SoC Dashboard", version="1.0.0")


class SimBridgeClient:
    """Thread-safe JSON-over-stdio client for the Verilator automotive_soc_top bridge."""

    def __init__(self, bin_path: Path):
        self.bin_path = bin_path
        self.proc: Optional[subprocess.Popen] = None
        self.lock = threading.Lock()

    def _ensure_started(self):
        if self.proc is None or self.proc.poll() is not None:
            if not self.bin_path.exists():
                raise RuntimeError(f"Verilator sim_bridge binary not found at {self.bin_path}")
            self.proc = subprocess.Popen(
                [str(self.bin_path)],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                cwd=str(ROOT_DIR),
                bufsize=1,
            )

    def command(self, cmd_line: str) -> dict:
        with self.lock:
            self._ensure_started()
            assert self.proc is not None and self.proc.stdin is not None and self.proc.stdout is not None
            self.proc.stdin.write(cmd_line.strip() + "\n")
            self.proc.stdin.flush()
            line = self.proc.stdout.readline()
            if not line:
                raise RuntimeError("sim_bridge terminated unexpectedly")
            return json.loads(line)

    def close(self):
        with self.lock:
            if self.proc is not None and self.proc.poll() is None:
                try:
                    assert self.proc.stdin is not None
                    self.proc.stdin.write("QUIT\n")
                    self.proc.stdin.flush()
                    self.proc.wait(timeout=2)
                except Exception:
                    self.proc.kill()
                self.proc = None


sim_client = SimBridgeClient(SIM_BIN)


class FaultInjectReq(BaseModel):
    fault_id: int = Field(..., ge=0, le=255)
    subsys: int = Field(..., ge=0, le=15)
    sev: int = Field(..., ge=0, le=3)
    ch: int = Field(..., ge=0, le=15)


class ClearReq(BaseModel):
    auth_key: str = "0xA55A"


class StallReq(BaseModel):
    stall: bool


@app.on_event("shutdown")
def shutdown_event():
    sim_client.close()


@app.get("/", response_class=HTMLResponse)
def index():
    return FileResponse(FRONTEND_HTML)


@app.get("/api/status")
def get_status():
    try:
        data = sim_client.command("STATUS")
        data["mode"] = "RTL_SIMULATION"
        return data
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc))


@app.post("/api/inject")
def inject_fault(req: FaultInjectReq):
    try:
        data = sim_client.command(f"INJECT {req.fault_id} {req.subsys} {req.sev} {req.ch}")
        data["mode"] = "RTL_SIMULATION"
        return data
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc))


@app.post("/api/clear")
def clear_faults(req: ClearReq):
    key = req.auth_key.strip()
    if not key.startswith("0x") and not key.isdigit():
        raise HTTPException(status_code=400, detail="Invalid auth_key format")
    try:
        data = sim_client.command(f"CLEAR {key}")
        data["mode"] = "RTL_SIMULATION"
        return data
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc))


@app.post("/api/stall")
def stall_cpu(req: StallReq):
    try:
        data = sim_client.command(f"STALL {1 if req.stall else 0}")
        data["mode"] = "RTL_SIMULATION"
        return data
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc))


@app.post("/api/reset")
def reset_sim():
    try:
        data = sim_client.command("RESET")
        data["mode"] = "RTL_SIMULATION"
        return data
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc))


@app.post("/api/scenario/{name}")
def run_scenario(name: str):
    scenarios = {
        "motor_pri": (0x01, 0, 2, 0),
        "motor_both": None,
        "sensor_pri": (0x10, 1, 2, 0),
        "thermal_warn": (0x04, 0, 1, 0),
        "bat_crit": (0x20, 2, 3, 0),
    }
    if name not in scenarios:
        raise HTTPException(status_code=404, detail="Unknown scenario")
    try:
        if name == "motor_both":
            sim_client.command("INJECT 1 0 2 0")
            data = sim_client.command("INJECT 2 0 2 1")
        else:
            fid, sub, sev, ch = scenarios[name]
            data = sim_client.command(f"INJECT {fid} {sub} {sev} {ch}")
        data["mode"] = "RTL_SIMULATION"
        return data
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc))


@app.get("/api/logs/csv")
def export_logs_csv():
    data = sim_client.command("STATUS")
    buf = io.StringIO()
    writer = csv.writer(buf)
    writer.writerow(["cycle", "fault_id", "subsys", "severity", "channel", "op_mode", "latency_cycles"])
    for r in data.get("logs", []):
        writer.writerow([r["cycle"], r["fault_id"], r["subsys"], r["sev"], r["ch"], r["op_mode"], r["latency"]])
    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=recovery_event_logs.csv"},
    )


@app.get("/api/benchmarks")
def get_benchmarks():
    if BENCH_JSON.exists():
        return json.loads(BENCH_JSON.read_text())
    return {"available": False, "message": "Run 'make benchmark' to generate measurements."}


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8000)
