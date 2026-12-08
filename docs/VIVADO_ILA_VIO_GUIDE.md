# Vivado VIO & ILA Operation Guide

## 1. VIO (`vio_0`) Probe Reference

### Output Probes (Control Inputs to FPGA)
| Probe Name | Width | Function | Example Values |
|---|---|---|---|
| `vio_inj_trig` (`probe_out0`) | 1 | Rising-edge fault injection trigger | Toggle `0 -> 1 -> 0` |
| `vio_fault_id` (`probe_out1`) | 8 | Fault ID (`0x01`..`0x33`) | `0x01` (Motor Pri), `0x10` (Sensor Pri), `0x20` (Bat OV) |
| `vio_subsys_id` (`probe_out2`) | 4 | Subsystem (`0..3`) | `0`=Motor, `1`=Sensor, `2`=Battery, `3`=Comm |
| `vio_severity` (`probe_out3`) | 2 | Severity (`0..3`) | `0`=INFO, `1`=WARN, `2`=MAJOR, `3`=CRIT |
| `vio_channel_id` (`probe_out4`) | 4 | Affected Channel | `0`=Primary, `1`=Redundant |
| `vio_cpu_stall` (`probe_out5`) | 1 | Stalls PicoRV32 CPU | `1`=Stalled, `0`=Running |
| `vio_rst_req` (`probe_out6`) | 1 | Synchronous VIO reset | `1`=Reset, `0`=Run |
| `vio_clr_trig` (`probe_out7`) | 1 | Rising-edge fault clear trigger | Toggle `0 -> 1 -> 0` |
| `vio_clr_key` (`probe_out8`) | 16 | Clearance auth key | `0xA55A` (default) |

### Input Probes (Live FPGA Observation)
- `op_mode` (`probe_in0`, 2b): `0`=NORMAL, `1`=DEGRADED, `2`=LIMP_HOME, `3`=SAFE_SHUTDOWN
- `fsm_state` (`probe_in1`, 4b): `0`=IDLE .. `10`=COMPLETE, `12`=SAFE_STATE
- `safe_state` (`probe_in2`, 1b), `crit_latched` (`probe_in3`, 1b)
- `last_latency` (`probe_in4`, 16b): Recovery latency in 50 MHz clock cycles (`cycles * 20 ns`)
- `rec_irq` (`probe_in5`, 1b), `subsys_enable` (`probe_in6`, 4b), `red_sel` (`probe_in7`, 4b)
- `ch_health_packed` (`probe_in8`, 8b), `ch_enable_packed` (`probe_in9`, 8b), `derate_packed` (`probe_in10`, 12b), `fault_cnt_q` (`probe_in11`, 16b)

## 2. ILA (`ila_0`, 1024 samples @ 50 MHz) Trigger Recipes
1. **Fault Accepted:** `ext_fault_valid == 1` AND `ext_fault_ready == 1`
2. **Critical Safe-State:** `safe_state == 1` (Rising edge `0 -> 1`)
3. **Redundancy Switch:** `red_sel != 4'h0` (or `ch_enable_packed == 8'b0001_0001_0001_0010`)
4. **CPU-Stalled Recovery:** `vio_cpu_stall == 1` AND `ext_fault_valid == 1`
5. **Interrupt Generation:** `rec_irq == 1` (Rising edge `0 -> 1`)
