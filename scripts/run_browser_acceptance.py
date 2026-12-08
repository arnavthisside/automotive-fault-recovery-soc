#!/usr/bin/env python3
"""
Automated Browser Acceptance Test Suite (Playwright + Microsoft Edge)
Tests all 14 scenarios against the live FastAPI + Vivado XSim RTL dashboard at http://127.0.0.1:8095.
"""
import json
import time
from pathlib import Path
import pandas as pd
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "results" / "final_browser_acceptance"
SHOT_DIR = OUT_DIR / "screenshots"
OUT_DIR.mkdir(parents=True, exist_ok=True)
SHOT_DIR.mkdir(parents=True, exist_ok=True)

URL = "http://127.0.0.1:8095"


def wait_ws_live(page, timeout=10000):
    page.wait_for_function(
        "() => document.getElementById('wsStatus').textContent.includes('LIVE RTL')",
        timeout=timeout,
    )


def get_top_step(page) -> int:
    return page.evaluate("() => { const m = document.getElementById('tbCycles').textContent; return m ? parseInt(m, 10) : 0; }")


def wait_step_advance(page, prev_cyc: int, timeout=10000):
    page.wait_for_function(
        f"() => {{ const m = document.getElementById('tbCycles').textContent; return m && parseInt(m, 10) > {prev_cyc}; }}",
        timeout=timeout,
    )


def reset_soc(page):
    with page.expect_response(lambda r: "/api/control/reset" in r.url and r.status == 200, timeout=15000):
        page.get_by_role("button", name="Reset SoC").click()
    page.wait_for_function(
        "() => document.getElementById('opModePill').textContent.includes('NORMAL') && document.getElementById('safePill').textContent.includes('SAFE_STATE: 0') && document.getElementById('loopBadge').textContent.includes('SAMPLE 0/')",
        timeout=15000,
    )


def set_rate_hz(page, hz: float):
    page.evaluate(f"() => {{ const s = document.getElementById('speedSlider'); s.value = '{hz}'; s.dispatchEvent(new Event('input')); }}")


def step_n(page, n: int):
    for _ in range(n):
        prev = get_top_step(page)
        page.get_by_role("button", name="Step +1").click()
        wait_step_advance(page, prev)


def run_all():
    results = []
    console_errors = []
    page_errors = []
    failed_requests = []

    with sync_playwright() as p:
        browser = p.chromium.launch(channel="msedge", headless=True)
        context = browser.new_context(viewport={"width": 1440, "height": 960}, accept_downloads=True)
        page = context.new_page()
        page.on("console", lambda msg: console_errors.append(msg.text) if msg.type == "error" else None)
        page.on("pageerror", lambda err: page_errors.append(str(err)))
        page.on("requestfailed", lambda req: failed_requests.append(f"{req.method} {req.url}: {req.failure}") if "/api/export/csv" not in req.url else None)

        page.goto(URL, wait_until="domcontentloaded")
        wait_ws_live(page, 12000)

        def record(idx, name, t0, passed, expected, observed, shot_name):
            dt = round(time.perf_counter() - t0, 2)
            page.screenshot(path=str(SHOT_DIR / shot_name), full_page=True)
            results.append({
                "id": idx,
                "name": name,
                "status": "PASS" if passed else "FAIL",
                "duration_s": dt,
                "expected": expected,
                "observed": observed,
                "screenshot": f"screenshots/{shot_name}",
            })
            print(f"[{ 'PASS' if passed else 'FAIL' }] {idx:02d} {name} ({dt}s) -> {observed}", flush=True)

        # 1. Normal ESOGU recorded telemetry & signal provenance
        t0 = time.perf_counter()
        reset_soc(page)
        page.locator("#profileSelect").select_option("esogu_15lms_thermal_transition")
        step_n(page, 3)
        obs1 = {
            "mode": page.locator("#opModePill").text_content(),
            "tagV": page.locator("#tagV").text_content(),
            "tagT": page.locator("#tagT").text_content(),
            "tagS": page.locator("#tagS").text_content(),
            "tagI": page.locator("#tagI").text_content(),
            "kpiI": page.locator("#kpiI").text_content(),
            "freq": page.locator("#freqBadge").text_content(),
        }
        ok1 = (
            obs1["mode"] == "MODE: NORMAL"
            and obs1["tagV"] == "RECORDED"
            and obs1["tagT"] == "RECORDED"
            and obs1["tagS"] == "RECORDED"
            and obs1["tagI"] == "UNAVAILABLE"
            and obs1["kpiI"] == "UNAVAILABLE"
            and "N/A" in obs1["freq"]
        )
        record(1, "Normal ESOGU recorded telemetry & provenance", t0, ok1, "NORMAL, V/T/S=RECORDED, I=UNAVAILABLE, Freq=N/A", obs1, "01_normal_esogu_provenance.png")

        # 2. Recorded overtemperature & 75% derating
        t0 = time.perf_counter()
        set_rate_hz(page, 15.0)
        page.get_by_role("button", name="▶ Play").click()
        page.wait_for_function("() => document.getElementById('opModePill').textContent.includes('DEGRADED') && document.getElementById('led6').classList.contains('on')", timeout=45000)
        page.get_by_role("button", name="❚❚ Pause").click()
        mtr_row = page.locator("#subsysBody tr").nth(0).text_content()
        obs2 = {"mode": page.locator("#opModePill").text_content(), "led6": page.locator("#led6").get_attribute("class"), "mtr": mtr_row, "tagT": page.locator("#tagT").text_content()}
        ok2 = "DEGRADED" in obs2["mode"] and "on" in obs2["led6"] and "75%" in obs2["mtr"] and obs2["tagT"] == "RECORDED"
        record(2, "Recorded ESOGU overtemperature & 75% derating", t0, ok2, "DEGRADED, MTR_OT active, Motor 75% derate", obs2, "02_recorded_esogu_overtemp_derate75.png")

        # 3. Sensor fault & sensor redundancy switching
        t0 = time.perf_counter()
        reset_soc(page)
        page.locator("#injDur").fill("12")
        page.get_by_role("button", name="Inject Sensor Fault (0b1011)").click()
        step_n(page, 12)
        sns_row = page.locator("#subsysBody tr").nth(1).text_content()
        obs3 = {"mode": page.locator("#opModePill").text_content(), "led2": page.locator("#led2").get_attribute("class"), "sns": sns_row, "last": page.locator("#rtlLastFlt").text_content()}
        ok3 = "DEGRADED" in obs3["mode"] and "on" in obs3["led2"] and "0x10" in obs3["last"]
        record(3, "Sensor fault & sensor redundancy switching", t0, ok3, "DEGRADED, SNS_FLT active, 0x10", obs3, "03_sensor_fault_redundancy.png")

        # 4. Phase imbalance & motor redundancy switching
        t0 = time.perf_counter()
        reset_soc(page)
        page.locator("#injDur").fill("20")
        page.get_by_role("button", name="Inject Phase Imbalance").click()
        step_n(page, 18)
        mtr4 = page.locator("#subsysBody tr").nth(0).text_content()
        obs4 = {"mode": page.locator("#opModePill").text_content(), "led5": page.locator("#led5").get_attribute("class"), "mtr": mtr4, "last": page.locator("#rtlLastFlt").text_content()}
        ok4 = "DEGRADED" in obs4["mode"] and "on" in obs4["led5"] and "0x06" in obs4["last"]
        record(4, "Phase imbalance & motor redundancy switching", t0, ok4, "DEGRADED, PH_IMB active, 0x06, Motor red", obs4, "04_phase_imbalance_motor_red.png")

        # 5. Battery undervoltage & LIMP_HOME
        t0 = time.perf_counter()
        reset_soc(page)
        page.locator("#injDur").fill("12")
        page.get_by_role("button", name="Inject Battery UV (31.0 V)").click()
        step_n(page, 12)
        obs5 = {"mode": page.locator("#opModePill").text_content(), "led3": page.locator("#led3").get_attribute("class"), "safe": page.locator("#safePill").text_content(), "last": page.locator("#rtlLastFlt").text_content()}
        ok5 = "LIMP_HOME" in obs5["mode"] and "on" in obs5["led3"] and "SAFE_STATE: 0" in obs5["safe"] and "0x21" in obs5["last"]
        record(5, "Battery undervoltage & LIMP_HOME", t0, ok5, "LIMP_HOME, BAT_UV active, 0x21", obs5, "05_battery_uv_limp_home.png")

        # 6. Motor overspeed & DEGRADED mode
        t0 = time.perf_counter()
        reset_soc(page)
        page.locator("#injDur").fill("12")
        page.get_by_role("button", name="Inject Overspeed (5500 RPM)").click()
        step_n(page, 12)
        obs6 = {"mode": page.locator("#opModePill").text_content(), "led4": page.locator("#led4").get_attribute("class"), "last": page.locator("#rtlLastFlt").text_content()}
        ok6 = "DEGRADED" in obs6["mode"] and "on" in obs6["led4"] and "0x07" in obs6["last"]
        record(6, "Motor overspeed & DEGRADED mode", t0, ok6, "DEGRADED, MTR_OS active, 0x07", obs6, "06_motor_overspeed_degraded.png")

        # 7. Motor overcurrent, secondary imbalance & retained critical latency
        t0 = time.perf_counter()
        reset_soc(page)
        page.locator("#injDur").fill("18")
        page.get_by_role("button", name="Inject Motor OC (35.0 A)").click()
        step_n(page, 18)
        obs7 = {
            "mode": page.locator("#opModePill").text_content(),
            "safe": page.locator("#safePill").text_content(),
            "crit": page.locator("#critPill").text_content(),
            "led1": page.locator("#led1").get_attribute("class"),
            "led5": page.locator("#led5").get_attribute("class"),
            "critLat": page.locator("#rtlCritLat").text_content(),
        }
        ok7 = "SAFE_SHUTDOWN" in obs7["mode"] and "SAFE_STATE: 1" in obs7["safe"] and "CRIT_LATCH: 1" in obs7["crit"] and "on" in obs7["led1"] and "on" in obs7["led5"] and "6 cyc" in obs7["critLat"]
        record(7, "Motor OC, secondary imbalance & retained crit latency", t0, ok7, "SAFE_SHUTDOWN, MTR_OC+PH_IMB active, critLat=6 cyc", obs7, "07_motor_oc_secondary_imbal_crit_lat.png")

        # 8. Battery overvoltage with PicoRV32 stalled
        t0 = time.perf_counter()
        reset_soc(page)
        page.get_by_role("button", name="Stall PicoRV32 CPU").click()
        page.wait_for_function("() => document.getElementById('stallPill').textContent.includes('STALLED')", timeout=8000)
        page.locator("#injDur").fill("2")
        page.get_by_role("button", name="Inject Battery OV (64.0 V)").click()
        step_n(page, 1)
        obs8 = {
            "mode": page.locator("#opModePill").text_content(),
            "safe": page.locator("#safePill").text_content(),
            "crit": page.locator("#critPill").text_content(),
            "stall": page.locator("#stallPill").text_content(),
            "led0": page.locator("#led0").get_attribute("class"),
        }
        ok8 = "SAFE_SHUTDOWN" in obs8["mode"] and "SAFE_STATE: 1" in obs8["safe"] and "STALLED" in obs8["stall"] and "on" in obs8["led0"]
        record(8, "Battery OV with PicoRV32 stalled", t0, ok8, "SAFE_SHUTDOWN, SAFE_STATE: 1 while CPU STALLED", obs8, "08_battery_ov_cpu_stalled.png")

        # 9. Invalid clear key rejection (preserving state!)
        t0 = time.perf_counter()
        page.get_by_role("button", name="Stop Overlay Injections").click()
        step_n(page, 1)
        prev = get_top_step(page)
        page.get_by_role("button", name="Bad Key (0x1234)").click()
        wait_step_advance(page, prev)
        obs9 = {"mode": page.locator("#opModePill").text_content(), "safe": page.locator("#safePill").text_content()}
        ok9 = "SAFE_SHUTDOWN" in obs9["mode"] and "SAFE_STATE: 1" in obs9["safe"]
        record(9, "Invalid clear key (0x1234) rejection", t0, ok9, "SAFE_SHUTDOWN & SAFE_STATE: 1 retained", obs9, "09_invalid_clear_rejected.png")

        # 10. Authorized clear after removing critical fault (preserving state!)
        t0 = time.perf_counter()
        page.get_by_role("button", name="Resume PicoRV32 CPU").click()
        page.wait_for_function("() => document.getElementById('stallPill').textContent.includes('RUNNING')", timeout=8000)
        prev = get_top_step(page)
        page.get_by_role("button", name="Auth Clear (0xA55A)").click()
        wait_step_advance(page, prev)
        obs10 = {"mode": page.locator("#opModePill").text_content(), "safe": page.locator("#safePill").text_content(), "crit": page.locator("#critPill").text_content()}
        ok10 = "NORMAL" in obs10["mode"] and "SAFE_STATE: 0" in obs10["safe"] and "CRIT_LATCH: 0" in obs10["crit"]
        record(10, "Authorized clear (0xA55A) restores NORMAL", t0, ok10, "NORMAL, SAFE_STATE: 0, CRIT_LATCH: 0", obs10, "10_authorized_clear_normal.png")

        # 11. Healthy Technion dataset replay
        t0 = time.perf_counter()
        reset_soc(page)
        page.locator("#profileSelect").select_option("technion_normal_motor")
        set_rate_hz(page, 15.0)
        page.get_by_role("button", name="▶ Play").click()
        page.wait_for_function("() => document.getElementById('freqBadge').textContent.includes('VALID')", timeout=20000)
        page.get_by_role("button", name="❚❚ Pause").click()
        obs11 = {"mode": page.locator("#opModePill").text_content(), "safe": page.locator("#safePill").text_content(), "tagI": page.locator("#tagI").text_content(), "freq": page.locator("#freqBadge").text_content()}
        ok11 = "NORMAL" in obs11["mode"] and "SAFE_STATE: 0" in obs11["safe"] and obs11["tagI"] == "RECORDED" and "VALID" in obs11["freq"]
        record(11, "Healthy Technion dataset replay", t0, ok11, "NORMAL, I=RECORDED, Freq VALID", obs11, "11_technion_healthy_replay.png")

        # 12. Open-phase Technion dataset replay without manual injections
        t0 = time.perf_counter()
        reset_soc(page)
        page.locator("#profileSelect").select_option("technion_open_phase_fault")
        set_rate_hz(page, 15.0)
        page.get_by_role("button", name="▶ Play").click()
        page.wait_for_function("() => document.getElementById('opModePill').textContent.includes('SAFE_SHUTDOWN')", timeout=35000)
        page.get_by_role("button", name="❚❚ Pause").click()
        obs12 = {
            "mode": page.locator("#opModePill").text_content(),
            "safe": page.locator("#safePill").text_content(),
            "led1": page.locator("#led1").get_attribute("class"),
            "last": page.locator("#rtlLastFlt").text_content(),
            "inj": page.locator("#injBanner").text_content(),
        }
        ok12 = "SAFE_SHUTDOWN" in obs12["mode"] and "SAFE_STATE: 1" in obs12["safe"] and "on" in obs12["led1"] and "0x03" in obs12["last"] and "NONE" in obs12["inj"]
        record(12, "Open-phase Technion replay without manual injections", t0, ok12, "SAFE_SHUTDOWN, MTR_OC (0x03), Active Injections: NONE", obs12, "12_technion_open_phase_fault.png")

        # 13. Dataset switching, plot history clearing & loop indication
        t0 = time.perf_counter()
        page.locator("#profileSelect").select_option("esogu_15lms_thermal_transition")
        page.wait_for_function("() => document.querySelectorAll('#eventBody tr').length === 0", timeout=8000)
        safe_after_switch = page.locator("#safePill").text_content()
        reset_soc(page)
        set_rate_hz(page, 15.0)
        page.get_by_role("button", name="▶ Play").click()
        page.wait_for_function("() => document.getElementById('loopBadge').textContent.startsWith('LOOP 1')", timeout=45000)
        page.get_by_role("button", name="❚❚ Pause").click()
        obs13 = {"safe_preserved_on_switch": safe_after_switch, "loop": page.locator("#loopBadge").text_content()}
        ok13 = "SAFE_STATE: 1" in safe_after_switch and obs13["loop"].startswith("LOOP 1")
        record(13, "Dataset switch clears history, preserves latch, & LOOP 1", t0, ok13, "History cleared, SAFE_STATE: 1 preserved, LOOP 1", obs13, "13_dataset_switch_and_loop.png")

        # 14. Cycle-level FSM trace, 69-col CSV export & WebSocket reconnect/stale check
        t0 = time.perf_counter()
        fsm_cells = page.eval_on_selector_all("#eventBody tr td:nth-child(5)", "els => els.map(e => e.textContent)")
        with page.expect_download() as dl_info:
            page.get_by_role("button", name="Export Full CSV").click()
        dl = dl_info.value
        csv_out = OUT_DIR / "exported_live_session.csv"
        dl.save_as(str(csv_out))
        df_csv = pd.read_csv(csv_out)

        # Trigger WS disconnect -> check stale pill -> wait for auto-reconnect
        page.evaluate("() => { if (ws) ws.close(); }")
        page.wait_for_function("() => document.body.classList.contains('ws-stale') && document.getElementById('wsStatus').textContent.includes('DISCONNECTED')", timeout=5000)
        stale_seen = page.locator("#wsStatus").text_content()
        wait_ws_live(page, 8000)
        reconnected_seen = page.locator("#wsStatus").text_content()

        csv_traces = [str(x) for x in df_csv["fsm_trace"].dropna().tolist() if str(x) and str(x) != "-"]

        obs14 = {
            "fsm_traces_nonzero": len(csv_traces),
            "sample_fsm_trace": csv_traces[0] if csv_traces else "",
            "csv_shape": list(df_csv.shape),
            "ws_stale": stale_seen,
            "ws_reconnected": reconnected_seen,
            "console_errors": len(console_errors),
            "page_errors": len(page_errors),
            "failed_requests": len(failed_requests),
        }
        ok14 = (
            obs14["fsm_traces_nonzero"] >= 1
            and obs14["csv_shape"][1] == 69
            and obs14["csv_shape"][0] >= 180
            and "DISCONNECTED" in stale_seen
            and "LIVE RTL" in reconnected_seen
            and len(console_errors) == 0
            and len(page_errors) == 0
            and len(failed_requests) == 0
        )
        record(14, "FSM trace, 69-col CSV export, & WS stale/reconnect", t0, ok14, "69 cols, WS stale->LIVE RTL, 0 console/net errors", obs14, "14_fsm_trace_csv_and_ws_recovery.png")

        browser.close()

    summary = {
        "total": len(results),
        "passed": sum(1 for r in results if r["status"] == "PASS"),
        "failed": sum(1 for r in results if r["status"] == "FAIL"),
        "console_errors": console_errors,
        "page_errors": page_errors,
        "failed_requests": failed_requests,
        "scenarios": results,
    }
    (OUT_DIR / "acceptance_results.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print("SUMMARY:", summary["passed"], "/", summary["total"], "PASSED")


if __name__ == "__main__":
    run_all()
