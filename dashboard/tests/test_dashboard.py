from fastapi.testclient import TestClient
from dashboard.backend.app import app

client = TestClient(app)


def test_dashboard_end_to_end():
    r = client.get("/")
    assert r.status_code == 200

    r = client.post("/api/reset")
    assert r.status_code == 200
    assert r.json()["op_mode"] == 0

    # Inject primary motor fault -> DEGRADED + redundant selected
    r = client.post("/api/inject", json={"fault_id": 1, "subsys": 0, "sev": 2, "ch": 0})
    assert r.status_code == 200
    data = r.json()
    assert data["op_mode"] == 1
    assert (data["red_sel"] & 1) == 1

    # Stall CPU and inject CRITICAL battery fault -> SAFE_SHUTDOWN
    r = client.post("/api/stall", json={"stall": True})
    assert r.status_code == 200
    assert r.json()["cpu_stall"] == 1

    r = client.post("/api/inject", json={"fault_id": 0x20, "subsys": 2, "sev": 3, "ch": 0})
    assert r.status_code == 200
    assert r.json()["safe_state"] == 1
    assert r.json()["op_mode"] == 3

    # Export CSV
    r = client.get("/api/logs/csv")
    assert r.status_code == 200
    assert "latency_cycles" in r.text
