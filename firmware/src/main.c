#include <stdint.h>
#include "register_map.h"
#include "uart.h"
#include "recovery.h"

extern uint32_t picorv32_set_irq_mask(uint32_t mask);

void irq_handler(uint32_t irqs) {
    (void)irqs;
    uint32_t sts = REC_INT_STATUS;
    if (sts) {
        g_irq_count++;
        if (g_sw_bench_active) {
            uint32_t flt = REC_ACTIVE_FAULT;
            uint32_t sev = (flt >> 12) & 0x3;
            uint32_t sub = (flt >> 8) & 0x3;
            uint32_t ch  = (flt >> 14) & 0x1;
            REC_SW_RECONFIG_OUT = (1U << (sub * 2 + ch)) | (1U << (8 + sub)) | (sev << 16);
            g_sw_irq_end_cycle = REC_TIMESTAMP_LO;
            g_sw_irq_done = 1;
        }
        REC_INT_STATUS = sts; /* W1C */
    }
}

static int streq(const char *a, const char *b) {
    while (*a && *b) {
        if (*a != *b) return 0;
        a++; b++;
    }
    return (*a == '\0' && *b == '\0');
}

static int starts_with(const char *s, const char *prefix) {
    while (*prefix) {
        if (*s != *prefix) return 0;
        s++; prefix++;
    }
    return 1;
}

static uint32_t parse_hex_or_dec(const char *s) {
    uint32_t val = 0;
    while (*s == ' ') s++;
    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) {
        s += 2;
        while (*s && *s != ' ') {
            val <<= 4;
            if (*s >= '0' && *s <= '9') val |= (uint32_t)(*s - '0');
            else if (*s >= 'a' && *s <= 'f') val |= (uint32_t)(*s - 'a' + 10);
            else if (*s >= 'A' && *s <= 'F') val |= (uint32_t)(*s - 'A' + 10);
            else break;
            s++;
        }
    } else {
        while (*s >= '0' && *s <= '9') {
            val = val * 10 + (uint32_t)(*s - '0');
            s++;
        }
    }
    return val;
}

static void handle_command(const char *cmd) {
    if (cmd[0] == '\0') return;

    if (streq(cmd, "help")) {
        uart_puts("Commands: help, status, channels, logs, policy, mode, latency, version,\n");
        uart_puts("          faults, inject <fid> <sub> <sev> <ch>, set_policy <sev> <val>,\n");
        uart_puts("          clear <key>, bench, monitor, thresholds, detected\n");
    } else if (streq(cmd, "status")) {
        recovery_print_status();
    } else if (streq(cmd, "channels")) {
        recovery_print_channels();
    } else if (streq(cmd, "logs")) {
        recovery_print_logs();
    } else if (streq(cmd, "policy")) {
        recovery_print_policies();
    } else if (streq(cmd, "mode")) {
        uart_puts("OP_MODE="); uart_puthex(REC_OP_MODE); uart_puts("\n");
    } else if (streq(cmd, "latency")) {
        uint32_t l = REC_LATENCY;
        uart_puts("Last="); uart_putdec(l & 0xFFFF);
        uart_puts(" cyc, Max="); uart_putdec((l >> 16) & 0xFFFF); uart_puts(" cyc\n");
    } else if (streq(cmd, "version")) {
        uart_puts("DeviceID="); uart_puthex(REC_DEVICE_ID);
        uart_puts(" HWVer="); uart_puthex(REC_HW_VERSION); uart_puts("\n");
    } else if (streq(cmd, "faults")) {
        uart_puts("Motor: 0x01..0x05 | Sensor: 0x10..0x14 | Bat: 0x20..0x24 | Comm: 0x30..0x33\n");
    } else if (starts_with(cmd, "inject ")) {
        const char *p = cmd + 7;
        uint32_t fid = parse_hex_or_dec(p);
        while (*p && *p != ' ') p++;
        while (*p == ' ') p++;
        uint32_t sub = parse_hex_or_dec(p);
        while (*p && *p != ' ') p++;
        while (*p == ' ') p++;
        uint32_t sev = parse_hex_or_dec(p);
        while (*p && *p != ' ') p++;
        while (*p == ' ') p++;
        uint32_t ch  = parse_hex_or_dec(p);
        recovery_inject_fault((uint8_t)fid, (uint8_t)sub, (uint8_t)sev, (uint8_t)ch);
        uart_puts("Injected fault "); uart_puthex(fid); uart_puts("\n");
    } else if (starts_with(cmd, "set_policy ")) {
        const char *p = cmd + 11;
        uint32_t sev = parse_hex_or_dec(p);
        while (*p && *p != ' ') p++;
        while (*p == ' ') p++;
        uint32_t val = parse_hex_or_dec(p);
        if (recovery_set_policy((uint8_t)sev, val) == 0) {
            recovery_commit_policy();
            uart_puts("Policy updated & committed.\n");
        } else {
            uart_puts("ERROR: Invalid or locked severity.\n");
        }
    } else if (starts_with(cmd, "clear")) {
        uint32_t key = 0;
        if (cmd[5] == ' ') key = parse_hex_or_dec(cmd + 6);
        if (recovery_clear_fault(0xF, (uint16_t)key) == 0) {
            uart_puts("Faults cleared.\n");
        } else {
            uart_puts("ERROR: Invalid auth key for critical fault.\n");
        }
    } else if (streq(cmd, "bench")) {
        recovery_run_sw_benchmark();
    } else if (streq(cmd, "monitor")) {
        monitor_print_status();
    } else if (streq(cmd, "thresholds")) {
        monitor_print_thresholds();
    } else if (streq(cmd, "detected")) {
        monitor_print_detected();
    } else {
        uart_puts("Unknown cmd. Type 'help'.\n");
    }
}

int main(void) {
    char cmd_buf[64];

    /* Use fast baud divider (4) in simulation; 434 on 50MHz hardware */
#ifdef SIM_FAST_UART
    uart_init(4);
#else
    uart_init(434);
#endif

    recovery_init();

    /* Unmask all PicoRV32 IRQs */
    picorv32_set_irq_mask(0x00000000);

    uart_puts("\n====================================================\n");
    uart_puts("RVCE CoE-EM x Greaves Electric Mobility\n");
    uart_puts("Automotive Fault Recovery SoC (PicoRV32 RV32I)\n");
    uart_puts("DeviceID: "); uart_puthex(REC_DEVICE_ID);
    uart_puts(" | Ver: "); uart_puthex(REC_HW_VERSION); uart_puts("\n");
    uart_puts("====================================================\n");
    uart_puts("BOOT_OK\n");

    while (1) {
        uart_puts("soc> ");
        uart_readline(cmd_buf, sizeof(cmd_buf));
        handle_command(cmd_buf);
    }

    return 0;
}
