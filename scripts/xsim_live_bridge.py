#!/usr/bin/env python3
"""
Persistent Windows-Native Vivado XSim Co-Simulation Bridge
Drives tb_dataset_replay (+INTERACTIVE=1) over persistent xsim.bat stdin/stdout.
All fault detection, feature extraction, and recovery actions originate directly
from the compiled SystemVerilog RTL running inside Vivado XSim.
"""
import json
import subprocess
import threading
import time
from pathlib import Path
from typing import Optional


class XSimLiveBridge:
    def __init__(self, repo_root: Path):
        self.repo_root = Path(repo_root)
        cfg_path = self.repo_root / "config" / "vivado_environment.json"
        self.cfg = json.loads(cfg_path.read_text(encoding="utf-8-sig"))
        self.sim_dir = (
            self.repo_root
            / "vivado"
            / "projects"
            / "dataset_demo"
            / "Automotive_Dataset_Demo.sim"
            / "sim_1"
            / "behav"
            / "xsim"
        )
        self.proc: Optional[subprocess.Popen] = None
        self.lock = threading.Lock()
        self.last_state: dict = {}
        self.last_step_wall_ms: float = 0.0
        self.total_steps: int = 0

    def start(self) -> dict:
        with self.lock:
            if self.proc is not None and self.proc.poll() is None:
                return self.last_state
            if not (self.sim_dir / "xsim.dir" / "tb_dataset_replay_behav").exists():
                raise RuntimeError(f"Compiled XSim snapshot not found in {self.sim_dir}")

            self.proc = subprocess.Popen(
                [
                    self.cfg["xsim_bat"],
                    "tb_dataset_replay_behav",
                    "-nolog",
                ],
                cwd=str(self.sim_dir),
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                bufsize=1,
            )
            assert self.proc.stdin and self.proc.stdout
            # Enable live mode at t=0 and run past RISC-V firmware boot (~660 us) until XSIM_READY
            self.proc.stdin.write("add_force /tb_dataset_replay/live_mode_en 1\nrun 700000 ns\n")
            self.proc.stdin.flush()

            boot_lines = []
            while True:
                line = self.proc.stdout.readline()
                if not line:
                    raise RuntimeError("XSim exited during boot:\n" + "".join(boot_lines[-10:]))
                boot_lines.append(line)
                if "XSIM_READY" in line:
                    break

            # Perform one idle nominal step to populate initial state
            return self._step_unlocked(480, 0, 0, 0, 0, 25, 0xF, False, False, 0x0000)

    def _step_unlocked(
        self,
        v_bus_u16: int,
        i_a_s16: int,
        i_b_s16: int,
        i_c_s16: int,
        speed_u16: int,
        temp_s16: int,
        sns_sts_u4: int,
        cpu_stall: bool,
        clear_req: bool,
        clear_key: int,
    ) -> dict:
        if self.proc is None or self.proc.poll() is not None:
            raise RuntimeError("XSim session is not running")
        assert self.proc.stdin and self.proc.stdout

        t0 = time.perf_counter()
        # Convert signed 16-bit to 16-bit unsigned hex for Tcl add_force
        ia_h = f"{i_a_s16 & 0xFFFF:04x}"
        ib_h = f"{i_b_s16 & 0xFFFF:04x}"
        ic_h = f"{i_c_s16 & 0xFFFF:04x}"
        tmp_h = f"{temp_s16 & 0xFFFF:04x}"

        cmds = [
            f"add_force /tb_dataset_replay/live_v_bus -radix unsigned {int(v_bus_u16) & 0xFFFF}",
            f"add_force /tb_dataset_replay/live_i_a -radix hex {ia_h}",
            f"add_force /tb_dataset_replay/live_i_b -radix hex {ib_h}",
            f"add_force /tb_dataset_replay/live_i_c -radix hex {ic_h}",
            f"add_force /tb_dataset_replay/live_speed -radix unsigned {int(speed_u16) & 0xFFFF}",
            f"add_force /tb_dataset_replay/live_temp -radix hex {tmp_h}",
            f"add_force /tb_dataset_replay/live_sns_sts -radix unsigned {int(sns_sts_u4) & 0xF}",
            f"add_force /tb_dataset_replay/live_cpu_stall -radix unsigned {1 if cpu_stall else 0}",
            f"add_force /tb_dataset_replay/live_clear_req -radix unsigned {1 if clear_req else 0}",
            f"add_force /tb_dataset_replay/live_clear_key -radix unsigned {int(clear_key) & 0xFFFF}",
            "add_force /tb_dataset_replay/live_step_req -radix unsigned 1",
            "run 340 ns",
            "add_force /tb_dataset_replay/live_step_req -radix unsigned 0",
            "add_force /tb_dataset_replay/live_clear_req -radix unsigned 0",
            "run 20 ns",
        ]
        self.proc.stdin.write("\n".join(cmds) + "\n")
        self.proc.stdin.flush()

        while True:
            line = self.proc.stdout.readline()
            if not line:
                raise RuntimeError("XSim terminated unexpectedly during step")
            s = line.strip()
            if s.startswith("XSIM_STATE:"):
                state = json.loads(s[len("XSIM_STATE:"):])
                self.last_step_wall_ms = round((time.perf_counter() - t0) * 1000.0, 2)
                self.total_steps += 1
                state["wall_step_ms"] = self.last_step_wall_ms
                self.last_state = state
                return state

    def step(
        self,
        v_bus_u16: int,
        i_a_s16: int,
        i_b_s16: int,
        i_c_s16: int,
        speed_u16: int,
        temp_s16: int,
        sns_sts_u4: int,
        cpu_stall: bool = False,
        clear_req: bool = False,
        clear_key: int = 0,
    ) -> dict:
        with self.lock:
            if self.proc is None or self.proc.poll() is not None:
                self.start()
            return self._step_unlocked(
                v_bus_u16, i_a_s16, i_b_s16, i_c_s16,
                speed_u16, temp_s16, sns_sts_u4,
                cpu_stall, clear_req, clear_key,
            )

    def reset(self) -> dict:
        self.close()
        return self.start()

    def close(self):
        with self.lock:
            if self.proc is not None and self.proc.poll() is None:
                try:
                    assert self.proc.stdin
                    self.proc.stdin.write("quit\n")
                    self.proc.stdin.flush()
                    self.proc.wait(timeout=3)
                except Exception:
                    self.proc.kill()
            self.proc = None


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    br = XSimLiveBridge(root)
    t_start = time.perf_counter()
    s0 = br.start()
    print(f"Booted in {time.perf_counter()-t_start:.2f}s -> mode={s0['op_mode']}, v_bus={s0['v_bus']}")
    t_b = time.perf_counter()
    for k in range(20):
        st = br.step(488, 0, 0, 0, 1500, 45, 0xF)
    dt = time.perf_counter() - t_b
    print(f"20 interactive XSim steps in {dt:.3f}s ({20.0/dt:.1f} steps/s, {dt/20.0*1000:.2f} ms/step)")
    st_ov = br.step(640, 0, 0, 0, 1500, 45, 0xF)
    print("Injected 64.0V OV ->", {k: st_ov[k] for k in ["op_mode", "safe_state", "crit_latched", "det_lat", "rec_lat"]})
    br.close()
