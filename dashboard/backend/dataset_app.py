#!/usr/bin/env python3
"""
FastAPI + WebSocket Backend for Real-World Dataset-Driven Automotive SoC Live Demo.
All monitoring features, fault detection, and recovery decisions come directly from
compiled SystemVerilog RTL running inside Vivado XSim via XSimLiveBridge.
"""
import asyncio
import csv
import io
import json
import sys
import threading
import time
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Dict, List, Optional

import pandas as pd
from fastapi import FastAPI, HTTPException, WebSocket, WebSocketDisconnect
from fastapi.responses import HTMLResponse, JSONResponse, StreamingResponse
from pydantic import BaseModel

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from xsim_live_bridge import XSimLiveBridge  # noqa: E402

FRONTEND_HTML = ROOT / "dashboard" / "frontend" / "dataset_dashboard.html"
META_PATH = ROOT / "datasets" / "dataset_metadata.json"
PROC_DIR = ROOT / "datasets" / "processed"

OP_MODE_NAMES = {0: "NORMAL", 1: "DEGRADED", 2: "LIMP_HOME", 3: "SAFE_SHUTDOWN"}
DERATE_NAMES = {0: "100% (NORMAL)", 1: "75%", 2: "50%", 3: "25%", 4: "0% (OFF)"}
SUBSYS_NAMES = {0: "MOTOR", 1: "SENSOR", 2: "BATTERY", 3: "COMM", 15: "INVALID"}
SEV_NAMES = {0: "INFO", 1: "WARNING", 2: "MAJOR", 3: "CRITICAL"}
FLT_NAMES = {
    0x00: "NONE",
    0x03: "FLT_MTR_OVERCURRENT",
    0x04: "FLT_MTR_OVERTEMP",
    0x06: "FLT_MTR_PHASE_IMBAL",
    0x07: "FLT_MTR_OVERSPEED",
    0x10: "FLT_SNS_PRI_FAIL",
    0x20: "FLT_BAT_OVERVOLT",
    0x21: "FLT_BAT_UNDERVOLT",
}
FSM_NAMES = {
    0: "IDLE",
    1: "CAPTURE_EVENT",
    2: "VALIDATE_EVENT",
    3: "CLASSIFY_FAULT",
    4: "LOOKUP_POLICY",
    5: "CHECK_CHANNEL_HEALTH",
    6: "SELECT_ACTION",
    7: "EXECUTE_RECOVERY",
    8: "VERIFY_RECOVERY",
    9: "LOG_EVENT",
    10: "COMPLETE",
    11: "ESCALATE",
    12: "SAFE_STATE",
}
FAULT_LABELS = [
    (0, "BAT_OV", "Battery Overvoltage"),
    (1, "MTR_OC", "Motor Overcurrent"),
    (2, "SNS_FLT", "Sensor Abnormal"),
    (3, "BAT_UV", "Battery Undervoltage"),
    (4, "MTR_OS", "Motor Overspeed"),
    (5, "PH_IMBAL", "Phase Imbalance"),
    (6, "MTR_OT", "Motor Overtemperature"),
]


class ProfileReq(BaseModel):
    profile: str


class SpeedReq(BaseModel):
    speed_hz: float


class FaultInjectReq(BaseModel):
    fault_type: str
    magnitude: Optional[float] = None
    duration_steps: int = 3


class StallReq(BaseModel):
    stalled: bool


class ClearReq(BaseModel):
    auth_key: str = "0xA55A"


class DatasetSimController:
    def __init__(self, repo_root: Path):
        self.repo_root = Path(repo_root)
        self.bridge = XSimLiveBridge(self.repo_root)
        self.meta = self._load_meta()
        self.profile_name: str = "esogu_15lms_thermal_transition"
        self.profile_source: str = "15LMS.csv"
        self.samples: List[dict] = []
        self.cursor: int = 0
        self.loop_count: int = 0
        self.segment_id: int = 1
        self.playing: bool = False
        self.speed_hz: float = 5.0
        self.cpu_stall: bool = False
        self.pending_clear_req: bool = False
        self.pending_clear_key: int = 0
        self.injections: Dict[str, dict] = {}
        self.historical_faults: int = 0
        self.history: List[dict] = []
        self.last_payload: dict = {}
        self.lock = threading.Lock()
        self._stop_event = threading.Event()
        self._worker_thread: Optional[threading.Thread] = None
        self._ws_clients: List[WebSocket] = []
        self._loop: Optional[asyncio.AbstractEventLoop] = None
        self._load_profile(self.profile_name)

    def _load_meta(self) -> dict:
        if META_PATH.exists():
            return json.loads(META_PATH.read_text(encoding="utf-8"))
        return {"profiles": []}

    def _load_profile(self, name: str):
        csv_path = PROC_DIR / f"{name}.csv"
        if not csv_path.exists():
            raise FileNotFoundError(
                f"Processed dataset CSV not found: {csv_path}. "
                "Run SETUP_DATASET_DEMO.bat (or scripts/acquire_datasets.py + scripts/dataset_adapter.py) "
                "to download and convert upstream datasets."
            )
        df = pd.read_csv(csv_path)
        self.samples = df.to_dict(orient="records")
        self.profile_name = name
        prof_meta = next((p for p in self.meta.get("profiles", []) if p["profile"] == name), {})
        self.profile_source = prof_meta.get("source_file", name)
        self.cursor = 0
        self.loop_count = 0
        self.segment_id += 1

    def start_backend(self, loop: asyncio.AbstractEventLoop):
        self._loop = loop
        rtl_state = self.bridge.start()
        self.last_payload = self._build_payload(rtl_state, None, [], {})
        self._stop_event.clear()
        self._worker_thread = threading.Thread(target=self._run_loop, daemon=True)
        self._worker_thread.start()

    def stop_backend(self):
        self._stop_event.set()
        if self._worker_thread and self._worker_thread.is_alive():
            self._worker_thread.join(timeout=2.0)
        self.bridge.close()

    def _run_loop(self):
        while not self._stop_event.is_set():
            should_step = False
            sleep_dt = 0.2
            with self.lock:
                if self.playing and self.samples:
                    should_step = True
                    sleep_dt = max(0.08, 1.0 / max(0.5, min(20.0, self.speed_hz)))
            if should_step:
                try:
                    payload = self.step_once()
                    self._broadcast(payload)
                except Exception as exc:
                    print(f"[DatasetSimController] step error: {exc}", flush=True)
                    with self.lock:
                        self.playing = False
            time.sleep(sleep_dt if should_step else 0.1)

    def _broadcast(self, payload: dict):
        if self._loop is None or not self._ws_clients:
            return
        msg = json.dumps(payload)
        for ws in list(self._ws_clients):
            try:
                asyncio.run_coroutine_threadsafe(ws.send_text(msg), self._loop)
            except Exception:
                pass

    def _signal_provenance(self, row: Optional[dict], active_inj: List[str]) -> dict:
        if row is None:
            return {k: "NOMINAL" for k in ("v_bus", "i_abc", "speed", "temp", "sns")}
        is_esogu = self.profile_name.startswith("esogu_")
        prov = {
            "v_bus": "RECORDED" if is_esogu else "NOMINAL",
            "i_abc": "UNAVAILABLE" if is_esogu else "RECORDED",
            "speed": "RECORDED",
            "temp": "RECORDED" if is_esogu else "NOMINAL",
            "sns": "NOMINAL",
        }
        if "ov" in active_inj or "uv" in active_inj:
            prov["v_bus"] = "INJECTED"
        if "oc" in active_inj or "imbal" in active_inj:
            prov["i_abc"] = "INJECTED"
        if "os" in active_inj:
            prov["speed"] = "INJECTED"
        if "ot" in active_inj:
            prov["temp"] = "INJECTED"
        if "sns" in active_inj:
            prov["sns"] = "INJECTED"
        return prov

    def _apply_injections(self, row: dict) -> tuple:
        vb = int(row["v_bus_u16"])
        ia = int(row["i_a_s16"])
        ib = int(row["i_b_s16"])
        ic = int(row["i_c_s16"])
        spd = int(row["speed_u16"])
        tmp = int(row["temp_s16"])
        sns = int(row["sensor_status_u4"])
        active_inj = []
        inj_details = []

        expired = []
        for ftype, cfg in self.injections.items():
            if cfg["remaining"] <= 0:
                expired.append(ftype)
                continue
            active_inj.append(ftype)
            mag = cfg.get("magnitude")
            if ftype == "ov":
                vb = int(round((mag if mag is not None else 64.0) * 10.0))
            elif ftype == "uv":
                vb = int(round((mag if mag is not None else 31.0) * 10.0))
            elif ftype == "oc":
                ia = int(round((mag if mag is not None else 35.0) * 10.0))
            elif ftype == "ot":
                tmp = int(round(mag if mag is not None else 92.0))
            elif ftype == "sns":
                sns = int(mag) if mag is not None else 0b1011
            elif ftype == "imbal":
                ia = int(round((mag if mag is not None else 22.0) * 10.0))
                ib = 0
                ic = 0
            elif ftype == "os":
                spd = int(round(mag if mag is not None else 5500.0))
            cfg["remaining"] -= 1
            inj_details.append({"type": ftype, "magnitude": mag, "remaining_after": cfg["remaining"]})
            if cfg["remaining"] <= 0:
                expired.append(ftype)

        for k in expired:
            self.injections.pop(k, None)
        return vb, ia, ib, ic, spd, tmp, sns, active_inj, inj_details

    def _build_payload(self, rtl: dict, row: Optional[dict], active_inj: List[str], inj_details: List[dict] | dict) -> dict:
        af = int(rtl.get("active_faults", 0))
        self.historical_faults |= af
        decoded_faults = [
            {
                "bit": bit,
                "code": code,
                "name": label,
                "active": bool((af >> bit) & 1),
                "historical": bool((self.historical_faults >> bit) & 1),
            }
            for bit, code, label in FAULT_LABELS
        ]
        op_mode = int(rtl.get("op_mode", 0))
        fsm_state = int(rtl.get("fsm_state", 0))
        last_fid = int(rtl.get("last_fault_id", 0))
        last_sub = int(rtl.get("last_subsys_id", 15))
        last_sev = int(rtl.get("last_severity", 0))
        det_lat = int(rtl.get("det_lat", 0))
        rec_lat = int(rtl.get("rec_lat", 0))
        e2e_lat = (det_lat + rec_lat) if (det_lat > 0 and rec_lat > 0) else 0
        freq_valid = int(rtl.get("freq_valid", 0))
        red_sel = int(rtl.get("red_sel", 0))
        sig_prov = self._signal_provenance(row, active_inj)

        subsystems = {
            "motor": {
                "ch_en": int(rtl.get("ch_en_mtr", 1)),
                "ch_iso": int(rtl.get("ch_iso_mtr", 0)),
                "red_sel": (red_sel >> 0) & 1,
                "derate_code": int(rtl.get("derate_mtr", 0)),
                "derate_label": DERATE_NAMES.get(int(rtl.get("derate_mtr", 0)), "UNKNOWN"),
            },
            "sensor": {
                "ch_en": int(rtl.get("ch_en_sns", 1)),
                "ch_iso": int(rtl.get("ch_iso_sns", 0)),
                "red_sel": (red_sel >> 1) & 1,
                "derate_code": int(rtl.get("derate_sns", 0)),
                "derate_label": DERATE_NAMES.get(int(rtl.get("derate_sns", 0)), "UNKNOWN"),
            },
            "battery": {
                "ch_en": int(rtl.get("ch_en_bat", 1)),
                "ch_iso": int(rtl.get("ch_iso_bat", 0)),
                "red_sel": (red_sel >> 2) & 1,
                "derate_code": int(rtl.get("derate_bat", 0)),
                "derate_label": DERATE_NAMES.get(int(rtl.get("derate_bat", 0)), "UNKNOWN"),
            },
            "comm": {
                "ch_en": int(rtl.get("ch_en_com", 1)),
                "ch_iso": int(rtl.get("ch_iso_com", 0)),
                "red_sel": (red_sel >> 3) & 1,
                "derate_code": int(rtl.get("derate_com", 0)),
                "derate_label": DERATE_NAMES.get(int(rtl.get("derate_com", 0)), "UNKNOWN"),
            },
        }

        return {
            "profile": self.profile_name,
            "source_file": self.profile_source,
            "segment_id": self.segment_id,
            "loop_count": self.loop_count,
            "playing": self.playing,
            "speed_hz": self.speed_hz,
            "cursor": self.cursor,
            "total_samples": len(self.samples),
            "cpu_stall": self.cpu_stall,
            "active_injections": active_inj,
            "active_injections_detail": inj_details if isinstance(inj_details, list) else [],
            "signal_provenance": sig_prov,
            "dataset_row": {
                "sample_idx": int(row["sample_idx"]) if row else 0,
                "dataset_time_s": float(row["dataset_time_s"]) if row else 0.0,
                "dataset_timestamp": str(row.get("dataset_timestamp", "")) if row else "",
                "provenance": str(row.get("provenance", "IDLE")) if row else "IDLE",
                "ac_current_provenance": str(row.get("ac_current_provenance", "NONE")) if row else "NONE",
                "dc_link_current_a": float(row.get("dc_link_current_a", 0.0)) if row else 0.0,
                "natural_overtemp": int(row.get("natural_overtemp", 0)) if row else 0,
            },
            "rtl": {
                **rtl,
                "v_bus_v": round(int(rtl.get("v_bus", 480)) / 10.0, 2),
                "v_bus_filt_v": round(int(rtl.get("v_bus_filt", 480)) / 10.0, 2),
                "i_a_a": round(int(rtl.get("i_a", 0)) / 10.0, 2),
                "i_b_a": round(int(rtl.get("i_b", 0)) / 10.0, 2),
                "i_c_a": round(int(rtl.get("i_c", 0)) / 10.0, 2),
                "i_a_filt_a": round(int(rtl.get("i_a_filt", 0)) / 10.0, 2),
                "i_b_filt_a": round(int(rtl.get("i_b_filt", 0)) / 10.0, 2),
                "i_c_filt_a": round(int(rtl.get("i_c_filt", 0)) / 10.0, 2),
                "i_peak_a": round(int(rtl.get("i_peak", 0)) / 10.0, 2),
                "i_rms_a": round(int(rtl.get("i_a_rms", rtl.get("i_rms", 0))) / 10.0, 2),
                "i_a_rms_a": round(int(rtl.get("i_a_rms", 0)) / 10.0, 2),
                "i_b_rms_a": round(int(rtl.get("i_b_rms", 0)) / 10.0, 2),
                "i_c_rms_a": round(int(rtl.get("i_c_rms", 0)) / 10.0, 2),
                "freq_hz_display": int(rtl.get("freq_hz", 0)) if freq_valid else None,
                "e2e_lat": e2e_lat,
                "op_mode_name": OP_MODE_NAMES.get(op_mode, f"MODE_{op_mode}"),
                "fsm_state_name": FSM_NAMES.get(fsm_state, f"FSM_{fsm_state}"),
                "last_fault_id_hex": f"0x{last_fid:02X}",
                "last_fault_name": FLT_NAMES.get(last_fid, f"FLT_0x{last_fid:02X}"),
                "last_subsys_name": SUBSYS_NAMES.get(last_sub, f"SUB_{last_sub}"),
                "last_severity_name": SEV_NAMES.get(last_sev, f"SEV_{last_sev}"),
                "historical_faults": self.historical_faults,
                "fault_flags": decoded_faults,
                "subsystems": subsystems,
            },
        }

    def step_once(self) -> dict:
        with self.lock:
            if not self.samples:
                raise RuntimeError("No dataset samples loaded")
            idx = self.cursor % len(self.samples)
            row = self.samples[idx]
            vb, ia, ib, ic, spd, tmp, sns, active_inj, inj_details = self._apply_injections(row)
            clr_req = self.pending_clear_req
            clr_key = self.pending_clear_key
            self.pending_clear_req = False
            self.pending_clear_key = 0
            cpu_stall = self.cpu_stall
            cur_loop = self.loop_count

        rtl_state = self.bridge.step(vb, ia, ib, ic, spd, tmp, sns, cpu_stall, clr_req, clr_key)

        with self.lock:
            next_idx = idx + 1
            if next_idx >= len(self.samples):
                self.cursor = 0
                self.loop_count += 1
            else:
                self.cursor = next_idx
            payload = self._build_payload(rtl_state, row, active_inj, inj_details)
            self.last_payload = payload
            r = payload["rtl"]
            dr = payload["dataset_row"]
            sp = payload["signal_provenance"]
            subs = r["subsystems"]
            self.history.append({
                "step": rtl_state.get("step"),
                "profile": self.profile_name,
                "source_file": self.profile_source,
                "segment_id": self.segment_id,
                "sample_idx": dr["sample_idx"],
                "dataset_time_s": dr["dataset_time_s"],
                "loop_count": cur_loop,
                "sim_ns": rtl_state.get("sim_ns"),
                "cycles": rtl_state.get("cycles"),
                "prov_v_bus": sp["v_bus"],
                "prov_i_abc": sp["i_abc"],
                "prov_speed": sp["speed"],
                "prov_temp": sp["temp"],
                "prov_sns": sp["sns"],
                "injected": ",".join(active_inj) if active_inj else "NONE",
                "v_bus_v": r["v_bus_v"],
                "v_bus_filt_v": r["v_bus_filt_v"],
                "i_a_a": r["i_a_a"],
                "i_b_a": r["i_b_a"],
                "i_c_a": r["i_c_a"],
                "i_a_filt_a": r["i_a_filt_a"],
                "i_b_filt_a": r["i_b_filt_a"],
                "i_c_filt_a": r["i_c_filt_a"],
                "speed_rpm": rtl_state.get("speed"),
                "speed_filt_rpm": rtl_state.get("speed_filt"),
                "temp_c": rtl_state.get("temp"),
                "temp_filt_c": rtl_state.get("temp_filt"),
                "i_a_rms_a": r["i_a_rms_a"],
                "i_b_rms_a": r["i_b_rms_a"],
                "i_c_rms_a": r["i_c_rms_a"],
                "i_peak_a": r["i_peak_a"],
                "imbal_ms": rtl_state.get("imbal_ms"),
                "thresh_imbal_ms": rtl_state.get("thresh_imbal_ms"),
                "thresh_v_ov_v": round(int(rtl_state.get("thresh_v_ov", 600)) / 10.0, 1),
                "thresh_v_uv_v": round(int(rtl_state.get("thresh_v_uv", 360)) / 10.0, 1),
                "thresh_i_oc_a": round(int(rtl_state.get("thresh_i_oc", 300)) / 10.0, 1),
                "thresh_speed_rpm": rtl_state.get("thresh_speed"),
                "thresh_temp_c": rtl_state.get("thresh_temp"),
                "freq_hz": r["freq_hz_display"] if r["freq_hz_display"] is not None else "N/A",
                "freq_valid": rtl_state.get("freq_valid"),
                "feat_win_valid": rtl_state.get("feat_win_valid"),
                "active_faults": rtl_state.get("active_faults"),
                "historical_faults": r["historical_faults"],
                "last_fault_id": r["last_fault_id_hex"],
                "last_fault_name": r["last_fault_name"],
                "last_severity": r["last_severity_name"],
                "mon_events": rtl_state.get("mon_events"),
                "det_ts": rtl_state.get("det_ts"),
                "det_lat": rtl_state.get("det_lat"),
                "rec_lat": rtl_state.get("rec_lat"),
                "e2e_lat": r["e2e_lat"],
                "last_crit_rec_lat": rtl_state.get("last_crit_rec_lat"),
                "op_mode": r["op_mode_name"],
                "fsm_state": r["fsm_state_name"],
                "fsm_trace": rtl_state.get("fsm_trace", ""),
                "safe_state": rtl_state.get("safe_state"),
                "crit_latched": rtl_state.get("crit_latched"),
                "ch_en_mtr": subs["motor"]["ch_en"],
                "ch_iso_mtr": subs["motor"]["ch_iso"],
                "red_sel_mtr": subs["motor"]["red_sel"],
                "derate_mtr": subs["motor"]["derate_label"],
                "ch_en_sns": subs["sensor"]["ch_en"],
                "ch_iso_sns": subs["sensor"]["ch_iso"],
                "red_sel_sns": subs["sensor"]["red_sel"],
                "ch_en_bat": subs["battery"]["ch_en"],
                "ch_iso_bat": subs["battery"]["ch_iso"],
                "ch_en_com": subs["comm"]["ch_en"],
                "ch_iso_com": subs["comm"]["ch_iso"],
                "cpu_stall": rtl_state.get("cpu_stall"),
            })
            if len(self.history) > 2000:
                self.history = self.history[-2000:]
            return payload

    def reset_sim(self) -> dict:
        with self.lock:
            self.playing = False
            self.cursor = 0
            self.loop_count = 0
            self.segment_id += 1
            self.cpu_stall = False
            self.injections.clear()
            self.historical_faults = 0
            self.history.clear()
        rtl_state = self.bridge.reset()
        with self.lock:
            self.last_payload = self._build_payload(rtl_state, None, [], [])
            return self.last_payload


controller = DatasetSimController(ROOT)


@asynccontextmanager
async def lifespan(app: FastAPI):
    loop = asyncio.get_running_loop()
    controller.start_backend(loop)
    try:
        yield
    finally:
        controller.stop_backend()


app = FastAPI(title="Automotive SoC Real-World Dataset Live Demo", lifespan=lifespan)


@app.get("/", response_class=HTMLResponse)
def get_dashboard():
    if not FRONTEND_HTML.exists():
        raise HTTPException(status_code=404, detail="dataset_dashboard.html not found")
    return HTMLResponse(FRONTEND_HTML.read_text(encoding="utf-8"))


@app.get("/api/profiles")
def get_profiles():
    meta = dict(controller.meta)
    enriched = []
    for p in meta.get("profiles", []):
        item = dict(p)
        item["available"] = (PROC_DIR / f"{p['profile']}.csv").exists()
        enriched.append(item)
    meta["profiles"] = enriched
    return JSONResponse(meta)


@app.get("/api/state")
def get_state():
    return JSONResponse(controller.last_payload)


@app.get("/api/history")
def get_history():
    with controller.lock:
        return JSONResponse({"history": controller.history[-200:]})


@app.post("/api/control/profile")
def set_profile(req: ProfileReq):
    try:
        with controller.lock:
            controller.playing = False
            controller._load_profile(req.profile)
            # Clear stale plot history in last_payload metadata without clearing HW safety latch
            payload = dict(controller.last_payload) if controller.last_payload else {}
            payload["profile"] = controller.profile_name
            payload["source_file"] = controller.profile_source
            payload["segment_id"] = controller.segment_id
            payload["cursor"] = 0
            payload["loop_count"] = 0
            payload["total_samples"] = len(controller.samples)
            controller.last_payload = payload
        controller._broadcast(payload)
        return JSONResponse({"status": "ok", "profile": req.profile, "segment_id": controller.segment_id, "total_samples": len(controller.samples)})
    except FileNotFoundError as exc:
        raise HTTPException(status_code=404, detail=str(exc))


@app.post("/api/control/start")
def start_playback(req: Optional[ProfileReq] = None):
    with controller.lock:
        if req and req.profile and req.profile != controller.profile_name:
            controller._load_profile(req.profile)
        controller.playing = True
    return JSONResponse({"status": "playing", "profile": controller.profile_name})


@app.post("/api/control/pause")
def pause_playback():
    with controller.lock:
        controller.playing = False
    return JSONResponse({"status": "paused"})


@app.post("/api/control/resume")
def resume_playback():
    with controller.lock:
        controller.playing = True
    return JSONResponse({"status": "playing"})


@app.post("/api/control/step")
def step_playback():
    payload = controller.step_once()
    controller._broadcast(payload)
    return JSONResponse(payload)


@app.post("/api/control/reset")
def reset_playback():
    payload = controller.reset_sim()
    controller._broadcast(payload)
    return JSONResponse(payload)


@app.post("/api/control/speed")
def set_speed(req: SpeedReq):
    with controller.lock:
        controller.speed_hz = max(0.5, min(20.0, float(req.speed_hz)))
    return JSONResponse({"speed_hz": controller.speed_hz})


@app.post("/api/fault/inject")
def inject_fault(req: FaultInjectReq):
    ftype = req.fault_type.lower().strip()
    if ftype not in {"ov", "uv", "oc", "ot", "sns", "imbal", "os"}:
        raise HTTPException(status_code=400, detail=f"Unsupported fault_type: {ftype}")
    with controller.lock:
        controller.injections[ftype] = {
            "magnitude": req.magnitude,
            "remaining": max(1, min(50, int(req.duration_steps))),
        }
    return JSONResponse({"status": "injected", "fault_type": ftype, "injections": controller.injections})


@app.post("/api/fault/clear_injections")
def clear_injections():
    with controller.lock:
        controller.injections.clear()
    return JSONResponse({"status": "cleared"})


@app.post("/api/soc/cpu_stall")
def set_cpu_stall(req: StallReq):
    with controller.lock:
        controller.cpu_stall = bool(req.stalled)
    payload = controller.step_once()
    controller._broadcast(payload)
    return JSONResponse(payload)


@app.post("/api/soc/clear")
def clear_soc_fault(req: ClearReq):
    try:
        key_val = int(req.auth_key, 0)
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid hex/int auth_key")
    with controller.lock:
        controller.pending_clear_req = True
        controller.pending_clear_key = key_val & 0xFFFF
    payload = controller.step_once()
    controller._broadcast(payload)
    return JSONResponse(payload)


@app.get("/api/export/csv")
def export_csv():
    with controller.lock:
        rows = list(controller.history)
    buf = io.StringIO()
    if rows:
        writer = csv.DictWriter(buf, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)
    else:
        buf.write("step,profile,source_file,sample_idx,dataset_time_s,loop_count,sim_ns,cycles,v_bus_v,op_mode\n")
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=automotive_rtl_live_session.csv"},
    )


@app.websocket("/ws")
async def websocket_endpoint(ws: WebSocket):
    await ws.accept()
    controller._ws_clients.append(ws)
    try:
        await ws.send_text(json.dumps(controller.last_payload))
        while True:
            await ws.receive_text()
    except WebSocketDisconnect:
        pass
    finally:
        if ws in controller._ws_clients:
            controller._ws_clients.remove(ws)
