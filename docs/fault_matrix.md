# Automotive Fault Matrix (Laboratory Proof-of-Concept)

> [!IMPORTANT]
> This fault matrix is an engineering design proposal for a laboratory proof-of-concept. It represents faults as abstract digital events and is **NOT** a validated ISO 26262 or production vehicle safety specification.

| Fault ID | Name | Subsystem | Default Severity | Default Recovery Action | Target Mode |
|---|---|---|---|---|---|
| `0x01` | `FLT_MTR_PRI_FAULT` | Motor Drive (`0`) | MAJOR | Isolate Pri, Switch to Redundant | DEGRADED |
| `0x02` | `FLT_MTR_RED_FAULT` | Motor Drive (`0`) | MAJOR | Isolate Red, Switch/Escalate if none | DEGRADED / LIMP_HOME |
| `0x03` | `FLT_MTR_OVERCURRENT` | Motor Drive (`0`) | CRITICAL | Disable Subsystem, Assert Safe-State, Latch | SAFE_SHUTDOWN |
| `0x04` | `FLT_MTR_OVERTEMP` | Motor Drive (`0`) | WARNING | Log, Apply 75% Derating | DEGRADED |
| `0x05` | `FLT_MTR_COMM_TIMEOUT` | Motor Drive (`0`) | MAJOR | Isolate, Switch Redundant / Escalate | DEGRADED |
| `0x10` | `FLT_SNS_PRI_FAIL` | Sensor (`1`) | MAJOR | Isolate Pri Sensor, Switch to Redundant | DEGRADED |
| `0x11` | `FLT_SNS_TIMEOUT` | Sensor (`1`) | WARNING | Log, Apply 75% Derating | DEGRADED |
| `0x12` | `FLT_SNS_OUT_OF_RANGE` | Sensor (`1`) | WARNING | Log, Apply 75% Derating | DEGRADED |
| `0x13` | `FLT_SNS_DISAGREE` | Sensor (`1`) | MAJOR | Isolate Affected, Switch Redundant | DEGRADED |
| `0x14` | `FLT_SNS_RED_FAIL` | Sensor (`1`) | MAJOR | Isolate Red Sensor, Escalate if Pri down | DEGRADED / LIMP_HOME |
| `0x20` | `FLT_BAT_OVERVOLT` | Battery (`2`) | CRITICAL | Disable, Assert Safe-State, Latch | SAFE_SHUTDOWN |
| `0x21` | `FLT_BAT_UNDERVOLT` | Battery (`2`) | MAJOR (Override) | Log, Apply 50% Derating | LIMP_HOME |
| `0x22` | `FLT_BAT_OVERTEMP` | Battery (`2`) | CRITICAL | Disable, Assert Safe-State, Latch | SAFE_SHUTDOWN |
| `0x23` | `FLT_BAT_OVERCURRENT` | Battery (`2`) | CRITICAL | Disable, Assert Safe-State, Latch | SAFE_SHUTDOWN |
| `0x24` | `FLT_BAT_COMM_FAIL` | Battery (`2`) | MAJOR (Override) | Log, 25% Derating, Disable Subsys | LIMP_HOME |
| `0x30` | `FLT_COM_TIMEOUT` | Comm (`3`) | WARNING | Log, Apply 75% Derating | DEGRADED |
| `0x31` | `FLT_COM_INVALID_MSG` | Comm (`3`) | INFO | Log Event Only | NORMAL |
| `0x32` | `FLT_COM_PRI_FAIL` | Comm (`3`) | MAJOR | Isolate Pri Comm, Switch to Redundant | DEGRADED |
| `0x33` | `FLT_COM_RED_FAIL` | Comm (`3`) | MAJOR | Isolate Red Comm, Escalate if Pri down | DEGRADED / LIMP_HOME |
