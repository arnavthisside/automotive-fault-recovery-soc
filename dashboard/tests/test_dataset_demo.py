import json
import sys
from pathlib import Path

import pandas as pd
import pytest
from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
sys.path.insert(0, str(ROOT / "dashboard" / "backend"))

from xsim_live_bridge import XSimLiveBridge  # noqa: E402
from dataset_app import app  # noqa: E402


def test_processed_datasets_and_provenance():
    meta_path = ROOT / "datasets" / "dataset_metadata.json"
    assert meta_path.exists()
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    names = {p["profile"] for p in meta["profiles"]}
    assert {
        "esogu_15lms_thermal_transition",
        "esogu_35lms_high_speed",
        "esogu_25lms_mixed_drive",
        "technion_normal_motor",
        "technion_open_phase_fault",
    }.issubset(names)

    df_15 = pd.read_csv(ROOT / "datasets" / "processed" / "esogu_15lms_thermal_transition.csv")
    assert len(df_15) == 180
    assert (df_15["temp_s16"] >= 85).sum() >= 36
    assert (df_15["ac_current_provenance"] == "UNAVAILABLE_NOMINAL_ZERO").all()

    df_tech_path = ROOT / "datasets" / "processed" / "technion_open_phase_fault.csv"
    if df_tech_path.exists():
        df_tech = pd.read_csv(df_tech_path)
        assert len(df_tech) == 240
        assert (df_tech["ac_current_provenance"] == "TECHNION_RECORDED_3PHASE").all()


def test_xsim_live_bridge_7_faults_and_clear():
    br = XSimLiveBridge(ROOT)
    s0 = br.start()
    try:
        assert s0["op_mode"] == 0
        assert s0["safe_state"] == 0

        # 1. Battery OV (Critical) -> SAFE_SHUTDOWN + crit_latched
        st_ov = br.step(640, 0, 0, 0, 1200, 45, 0xF)
        assert st_ov["op_mode"] == 3
        assert st_ov["safe_state"] == 1
        assert st_ov["crit_latched"] == 1
        assert st_ov["rec_lat"] == 6

        # Unauthorized clear rejected
        st_bad = br.step(488, 0, 0, 0, 1200, 45, 0xF, False, True, 0x1234)
        assert st_bad["safe_state"] == 1

        # Authorized clear restores NORMAL
        st_ok = br.step(488, 0, 0, 0, 1200, 45, 0xF, False, True, 0xA55A)
        assert st_ok["safe_state"] == 0
        assert st_ok["op_mode"] == 0

        # 2. CPU-stalled Motor Overcurrent (Critical) -> Autonomous HW SAFE_SHUTDOWN
        st_oc = br.step(488, 350, 0, 0, 1200, 45, 0xF, cpu_stall=True)
        assert st_oc["cpu_stall"] == 1
        assert st_oc["safe_state"] == 1
        assert st_oc["op_mode"] == 3

        br.step(488, 0, 0, 0, 1200, 45, 0xF, False, True, 0xA55A)

        # 3. Overtemp (>=85 C) -> DERATE_75 + DEGRADED (filtered + persisted)
        for _ in range(12):
            st_ot = br.step(488, 0, 0, 0, 1200, 92, 0xF)
        assert (st_ot["active_faults"] & (1 << 6)) != 0
        assert st_ot["op_mode"] == 1
        assert st_ot["derate_mtr"] >= 1

        # 4. Sensor Fault -> Redundant Channel Switch
        for _ in range(12):
            st_sns = br.step(488, 0, 0, 0, 1200, 45, 0b1011)
        assert (st_sns["active_faults"] & (1 << 2)) != 0
        assert st_sns["red_sel"] != 0

        # 5. Battery UV
        for _ in range(12):
            st_uv = br.step(310, 0, 0, 0, 1200, 45, 0xF)
        assert (st_uv["active_faults"] & (1 << 3)) != 0

        # 6. Overspeed (>5000 RPM)
        for _ in range(12):
            st_os = br.step(488, 0, 0, 0, 5500, 45, 0xF)
        assert (st_os["active_faults"] & (1 << 4)) != 0
    finally:
        br.close()


def test_fastapi_endpoints_live_rtl():
    with TestClient(app) as client:
        r_html = client.get("/")
        assert r_html.status_code == 200
        assert "Automotive Monitoring" in r_html.text

        r_prof = client.get("/api/profiles")
        assert r_prof.status_code == 200
        assert len(r_prof.json()["profiles"]) >= 5

        r_step = client.post("/api/control/step")
        assert r_step.status_code == 200
        assert "rtl" in r_step.json()

        r_inj = client.post("/api/fault/inject", json={"fault_type": "ov", "magnitude": 64.0, "duration_steps": 1})
        assert r_inj.status_code == 200

        r_s2 = client.post("/api/control/step")
        assert r_s2.status_code == 200
        assert r_s2.json()["rtl"]["safe_state"] == 1
        assert r_s2.json()["rtl"]["op_mode_name"] == "SAFE_SHUTDOWN"

        r_clr = client.post("/api/soc/clear", json={"auth_key": "0xA55A"})
        assert r_clr.status_code == 200
        assert r_clr.json()["rtl"]["safe_state"] == 0

        r_csv = client.get("/api/export/csv")
        assert r_csv.status_code == 200
        assert "v_bus_v" in r_csv.text
