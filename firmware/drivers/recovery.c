#include "recovery.h"
#include "register_map.h"
#include "uart.h"

volatile uint32_t g_irq_count = 0;
volatile uint32_t g_sw_bench_active = 0;
volatile uint32_t g_sw_irq_done = 0;
volatile uint32_t g_sw_irq_end_cycle = 0;

static const char *mode_name(uint32_t m) {
    switch (m & 0x3) {
        case 0: return "NORMAL";
        case 1: return "DEGRADED";
        case 2: return "LIMP_HOME";
        case 3: return "SAFE_SHUTDOWN";
        default: return "UNKNOWN";
    }
}

static const char *subsys_name(uint32_t s) {
    switch (s & 0x3) {
        case 0: return "MOTOR";
        case 1: return "SENSOR";
        case 2: return "BATTERY";
        case 3: return "COMM";
        default: return "UNK";
    }
}

void recovery_init(void) {
    /* Enable recovery hardware & all 4 interrupt sources */
    REC_GLOBAL_CTRL = 0x00000001;
    REC_TIMEOUT     = 32;
    REC_INT_STATUS  = 0x0000000F; /* Clear pending */
    REC_INT_ENABLE  = 0x0000000F;
    LOG_CTRL        = 0x00000005; /* log_en=1, overwrite_on_full=1 */
}

void recovery_inject_fault(uint8_t fault_id, uint8_t subsys, uint8_t sev, uint8_t ch) {
    uint32_t val = (1UL << 31) |
                   (((uint32_t)ch & 0xF) << 14) |
                   (((uint32_t)sev & 0x3) << 12) |
                   (((uint32_t)subsys & 0xF) << 8) |
                   ((uint32_t)fault_id & 0xFF);
    REC_FAULT_INJECT = val;
}

int recovery_clear_fault(uint8_t subsys_mask, uint16_t auth_key) {
    uint32_t status_before = REC_GLOBAL_STATUS;
    int crit_latched = (status_before >> 2) & 0x1;
    if (crit_latched && auth_key != CRIT_AUTH_KEY) {
        return -1; /* Rejected: invalid auth key */
    }
    REC_FAULT_CLEAR = (((uint32_t)auth_key) << 16) |
                      (((uint32_t)subsys_mask & 0xF) << 1) |
                      0x1U;
    return 0;
}

int recovery_set_policy(uint8_t sev, uint32_t policy_word) {
    if (sev >= SEV_CRITICAL) {
        return -1; /* Reject modifying mandatory critical safeguard */
    }
    switch (sev) {
        case SEV_INFO:    POL_SEV_INFO    = policy_word; break;
        case SEV_WARNING: POL_SEV_WARNING = policy_word; break;
        case SEV_MAJOR:   POL_SEV_MAJOR   = policy_word; break;
        default: return -1;
    }
    return 0;
}

void recovery_commit_policy(void) {
    REC_POLICY_COMMIT = 0x1U;
}

void recovery_print_status(void) {
    uint32_t sts  = REC_GLOBAL_STATUS;
    uint32_t mode = REC_OP_MODE;
    uint32_t act  = REC_ACTION;
    uint32_t lat  = REC_LATENCY;
    uint32_t flt  = REC_ACTIVE_FAULT;

    uart_puts("Mode: "); uart_puts(mode_name(mode));
    uart_puts(" | SafeState: "); uart_putdec((sts >> 1) & 1);
    uart_puts(" | CritLatch: "); uart_putdec((sts >> 2) & 1);
    uart_puts(" | IRQs: "); uart_putdec(g_irq_count);
    uart_puts("\nLast Action: "); uart_puthex(act & 0xFF);
    uart_puts(" | Latency: "); uart_putdec(lat & 0xFFFF); uart_puts(" cyc (max ");
    uart_putdec((lat >> 16) & 0xFFFF); uart_puts(")\n");
    if (flt & (1UL << 31)) {
        uart_puts("Last Fault: ID="); uart_puthex(flt & 0xFF);
        uart_puts(" Sub="); uart_puts(subsys_name((flt >> 8) & 0xF));
        uart_puts(" Sev="); uart_putdec((flt >> 12) & 0x3);
        uart_puts(" Ch="); uart_putdec((flt >> 14) & 0xF);
        uart_puts("\n");
    }
}

void recovery_print_channels(void) {
    uint32_t hlth = REC_CH_HEALTH;
    uint32_t iso  = REC_CH_ISOLATION;
    uint32_t rsel = REC_REDUNDANCY_SEL;
    uint32_t der  = REC_DERATING_STS;

    for (uint32_t s = 0; s < 4; s++) {
        uart_puts("  "); uart_puts(subsys_name(s));
        uart_puts(": Health="); uart_puthex((hlth >> (s * 2)) & 0x3);
        uart_puts(" Iso="); uart_puthex((iso >> (s * 2)) & 0x3);
        uart_puts(" Sel="); uart_puts(((rsel >> s) & 1) ? "RED" : "PRI");
        uart_puts(" DerateCode="); uart_putdec((der >> (s * 4)) & 0x7);
        uart_puts("\n");
    }
}

void recovery_print_logs(void) {
    uint32_t lsts = LOG_STATUS;
    uint32_t cnt  = lsts & 0xFF;
    uart_puts("Event Log Count: "); uart_putdec(cnt);
    uart_puts(" (Total: "); uart_putdec((lsts >> 16) & 0xFFFF);
    uart_puts(", Ovf: "); uart_putdec((lsts >> 10) & 1);
    uart_puts(")\n");

    for (uint32_t i = 0; i < cnt && i < 16; i++) {
        LOG_RD_INDEX = i;
        uint32_t w0 = LOG_DATA_W0;
        uint32_t w1 = LOG_DATA_W1;
        uint32_t w2 = LOG_DATA_W2;
        uart_puts("  #"); uart_putdec(w0 & 0xFFFF);
        uart_puts(" FID="); uart_puthex((w0 >> 16) & 0xFF);
        uart_puts(" Sub="); uart_puts(subsys_name((w0 >> 24) & 0xF));
        uart_puts(" Sev="); uart_putdec((w0 >> 28) & 0x3);
        uart_puts(" TS="); uart_putdec(w1);
        uart_puts(" Act="); uart_puthex(w2 & 0xFF);
        uart_puts(" Lat="); uart_putdec((w2 >> 16) & 0xFFFF);
        uart_puts(" cyc\n");
    }
}

void recovery_print_policies(void) {
    uart_puts("Policies: INFO="); uart_puthex(POL_SEV_INFO);
    uart_puts(" WARN="); uart_puthex(POL_SEV_WARNING);
    uart_puts(" MAJ="); uart_puthex(POL_SEV_MAJOR);
    uart_puts(" CRIT="); uart_puthex(POL_SEV_CRITICAL);
    uart_puts("\n");
}

/* Equivalent software-driven recovery action for HW vs SW latency comparison */
static inline void sw_perform_recovery_action(uint32_t fault_word) {
    uint32_t sev = (fault_word >> 12) & 0x3;
    uint32_t sub = (fault_word >> 8) & 0x3;
    uint32_t ch  = (fault_word >> 14) & 0x1;
    uint32_t out = 0;
    if (sev == SEV_CRITICAL) {
        out = 0xDEAD0003U; /* Safe state */
    } else if (sev == SEV_MAJOR) {
        out = (1U << (sub * 2 + ch)) | (1U << (8 + sub)); /* Isolate + switch */
    } else if (sev == SEV_WARNING) {
        out = (1U << (16 + sub)); /* Derate */
    }
    REC_SW_RECONFIG_OUT = out;
}

void recovery_run_sw_benchmark(void) {
    uint32_t t0, t1, hw_lat;
    uint32_t poll_lat_sum = 0, irq_lat_sum = 0;
    const uint32_t N = 5;

    uart_puts("=== HW vs SW Recovery Benchmark (50 MHz cycles) ===\n");

    /* 1. Hardware Recovery Baseline */
    recovery_inject_fault(FLT_MTR_PRI_FAULT, SUBSYS_MOTOR_DRIVE, SEV_MAJOR, 0);
    for (volatile int d = 0; d < 20; d++) {}
    hw_lat = REC_LATENCY & 0xFFFF;
    recovery_clear_fault(0xF, CRIT_AUTH_KEY);
    uart_puts("HW Recovery (MAJOR switch): "); uart_putdec(hw_lat); uart_puts(" cyc\n");

    /* 2. SW Polling Recovery Baseline */
    for (uint32_t i = 0; i < N; i++) {
        REC_INT_STATUS = 0xF;
        t0 = REC_TIMESTAMP_LO;
        REC_SW_RECONFIG_OUT = 0;
        /* Simulate fault arrival via MMIO */
        REC_FAULT_INJECT = (1UL << 31) | (SUBSYS_MOTOR_DRIVE << 8) | (SEV_MAJOR << 12) | FLT_MTR_PRI_FAULT;
        while ((REC_INT_STATUS & 0x1) == 0) {}
        sw_perform_recovery_action(REC_ACTIVE_FAULT);
        t1 = REC_TIMESTAMP_LO;
        poll_lat_sum += (t1 - t0);
        recovery_clear_fault(0xF, CRIT_AUTH_KEY);
    }
    uart_puts("SW Polling Mean: "); uart_putdec(poll_lat_sum / N); uart_puts(" cyc\n");

    /* 3. SW Interrupt-Driven Recovery Baseline */
    g_sw_bench_active = 1;
    for (uint32_t i = 0; i < N; i++) {
        REC_INT_STATUS = 0xF;
        g_sw_irq_done = 0;
        t0 = REC_TIMESTAMP_LO;
        REC_FAULT_INJECT = (1UL << 31) | (SUBSYS_MOTOR_DRIVE << 8) | (SEV_MAJOR << 12) | FLT_MTR_PRI_FAULT;
        while (!g_sw_irq_done) {}
        t1 = g_sw_irq_end_cycle;
        irq_lat_sum += (t1 - t0);
        recovery_clear_fault(0xF, CRIT_AUTH_KEY);
    }
    g_sw_bench_active = 0;
    uart_puts("SW IRQ Mean:     "); uart_putdec(irq_lat_sum / N); uart_puts(" cyc\n");
}

void monitor_print_status(void) {
    uint32_t v   = MON_V_BUS;
    uint32_t iab = MON_I_PH_AB;
    uint32_t ic  = MON_I_PH_C;
    uint32_t st  = MON_SPEED_TEMP;
    uint32_t pr  = MON_PEAK_RMS;
    uint32_t fq  = MON_FREQ_EST;
    uint32_t imb = MON_IMBALANCE;

    uart_puts("Monitor Vbus(0.1V): "); uart_putdec(v & 0xFFFF);
    uart_puts(" | Speed(RPM): "); uart_putdec(st & 0xFFFF);
    uart_puts(" | Temp(C): "); uart_putdec((st >> 16) & 0xFFFF); uart_puts("\n");
    uart_puts("Ia/Ib/Ic_filt(raw16): ");
    uart_puthex(iab & 0xFFFF); uart_puts(" ");
    uart_puthex((iab >> 16) & 0xFFFF); uart_puts(" ");
    uart_puthex(ic & 0xFFFF); uart_puts("\n");
    uart_puts("Ipeak(0.1A)="); uart_putdec(pr & 0xFFFF);
    uart_puts(" IrmsA(0.1A)="); uart_putdec((pr >> 16) & 0xFFFF);
    uart_puts(" Freq(Hz)="); uart_putdec(fq & 0xFFFF);
    uart_puts(" ImbalMS="); uart_putdec(imb); uart_puts("\n");
}

void monitor_print_thresholds(void) {
    uint32_t tv = MON_THRESH_V;
    uint32_t ti = MON_THRESH_I_SPD;
    uint32_t tt = MON_THRESH_TEMP;
    uint32_t tb = MON_THRESH_IMBAL;

    uart_puts("Thresh V_OV="); uart_putdec(tv & 0xFFFF);
    uart_puts(" V_UV="); uart_putdec((tv >> 16) & 0xFFFF);
    uart_puts(" I_OC="); uart_putdec(ti & 0xFFFF);
    uart_puts(" Spd="); uart_putdec((ti >> 16) & 0xFFFF);
    uart_puts(" Temp="); uart_putdec(tt & 0xFFFF);
    uart_puts(" ImbalMS="); uart_putdec(tb); uart_puts("\n");
}

void monitor_print_detected(void) {
    uint32_t sts = MON_STATUS;
    uint32_t lf  = MON_LAST_FAULT;
    uint32_t ts  = MON_DET_TIMESTAMP;
    uint32_t lat = MON_DET_LATENCY;
    uint32_t cnt = MON_EVENT_COUNT;

    uart_puts("MonSts="); uart_puthex(sts);
    uart_puts(" EvtCnt="); uart_putdec(cnt);
    if (lf & (1UL << 31)) {
        uart_puts(" LastFID="); uart_puthex(lf & 0xFF);
        uart_puts(" Sub="); uart_puts(subsys_name((lf >> 8) & 0xF));
        uart_puts(" Sev="); uart_putdec((lf >> 12) & 0x3);
        uart_puts(" TS="); uart_putdec(ts);
        uart_puts(" DetLat="); uart_putdec(lat & 0xFFFF); uart_puts(" cyc");
    }
    uart_puts("\n");
}
