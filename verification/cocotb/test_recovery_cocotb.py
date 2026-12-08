import os
import random
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

FAULTS = [
    (0x01, 0, 2, 0), # FLT_MTR_PRI_FAULT
    (0x02, 0, 2, 1), # FLT_MTR_RED_FAULT
    (0x03, 0, 3, 0), # FLT_MTR_OVERCURRENT (CRITICAL)
    (0x04, 0, 1, 0), # FLT_MTR_OVERTEMP (WARNING)
    (0x10, 1, 2, 0), # FLT_SNS_PRI_FAIL
    (0x11, 1, 1, 0), # FLT_SNS_TIMEOUT
    (0x20, 2, 3, 0), # FLT_BAT_OVERVOLT (CRITICAL)
    (0x21, 2, 2, 0), # FLT_BAT_UNDERVOLT
    (0x30, 3, 1, 0), # FLT_COM_TIMEOUT
    (0x31, 3, 0, 0), # FLT_COM_INVALID_MSG (INFO)
    (0x32, 3, 2, 0), # FLT_COM_PRI_FAIL
]

async def axi_write(dut, addr, data):
    await RisingEdge(dut.clk_i)
    dut.s_axi_awaddr_i.value = addr
    dut.s_axi_awvalid_i.value = 1
    dut.s_axi_wdata_i.value = data
    dut.s_axi_wstrb_i.value = 0xF
    dut.s_axi_wvalid_i.value = 1
    dut.s_axi_bready_i.value = 1
    while not (int(dut.s_axi_awready_o.value) and int(dut.s_axi_wready_o.value)):
        await RisingEdge(dut.clk_i)
    await RisingEdge(dut.clk_i)
    dut.s_axi_awvalid_i.value = 0
    dut.s_axi_wvalid_i.value = 0
    while not int(dut.s_axi_bvalid_o.value):
        await RisingEdge(dut.clk_i)
    await RisingEdge(dut.clk_i)
    dut.s_axi_bready_i.value = 0

@cocotb.test()
async def test_randomized_fault_injection(dut):
    """Constrained-random fault injection with reproducible seed=42."""
    rng = random.Random(42)
    cocotb.start_soon(Clock(dut.clk_i, 20, unit="ns").start())

    dut.rst_ni.value = 0
    dut.s_axi_awvalid_i.value = 0
    dut.s_axi_wvalid_i.value = 0
    dut.s_axi_bready_i.value = 0
    dut.s_axi_arvalid_i.value = 0
    dut.s_axi_rready_i.value = 0
    dut.ext_fault_valid_i.value = 0
    dut.gpio_fault_valid_i.value = 0
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    dut.rst_ni.value = 1
    for _ in range(3):
        await RisingEdge(dut.clk_i)

    latencies = []
    for i in range(25):
        fid, sub, sev, ch = rng.choice(FAULTS)
        await RisingEdge(dut.clk_i)
        dut.ext_fault_id_i.value = fid
        dut.ext_subsys_id_i.value = sub
        dut.ext_severity_i.value = sev
        dut.ext_channel_id_i.value = ch
        dut.ext_event_info_i.value = 0
        dut.ext_fault_valid_i.value = 1
        while not int(dut.ext_fault_ready_o.value):
            await RisingEdge(dut.clk_i)
        await RisingEdge(dut.clk_i)
        dut.ext_fault_valid_i.value = 0

        for _ in range(20):
            await RisingEdge(dut.clk_i)
            # Verify mutually exclusive enables every cycle
            for s in range(4):
                assert int(dut.ch_enable_o[s].value) != 3, f"Simultaneous enable on subsys {s}"

        lat = int(dut.last_latency_o.value)
        latencies.append(lat)
        assert 1 <= lat <= 16, f"Latency {lat} out of bounded range"

        # Periodically clear faults with auth key 0xA55A
        if sev == 3 or (i % 3 == 2):
            await axi_write(dut, 0x0034, 0xA55A001F)
            for _ in range(3):
                await RisingEdge(dut.clk_i)
            assert int(dut.op_mode_o.value) == 0, "Authorized clear did not restore NORMAL"

    dut._log.info(f"Cocotb randomized test passed 25 iterations; latencies={latencies}")
