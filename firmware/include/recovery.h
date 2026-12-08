#ifndef RECOVERY_H
#define RECOVERY_H

#include <stdint.h>

extern volatile uint32_t g_irq_count;
extern volatile uint32_t g_sw_bench_active;
extern volatile uint32_t g_sw_irq_done;
extern volatile uint32_t g_sw_irq_end_cycle;

void recovery_init(void);
void recovery_inject_fault(uint8_t fault_id, uint8_t subsys, uint8_t sev, uint8_t ch);
int  recovery_clear_fault(uint8_t subsys_mask, uint16_t auth_key);
int  recovery_set_policy(uint8_t sev, uint32_t policy_word);
void recovery_commit_policy(void);
void recovery_print_status(void);
void recovery_print_channels(void);
void recovery_print_logs(void);
void recovery_print_policies(void);
void recovery_run_sw_benchmark(void);
void monitor_print_status(void);
void monitor_print_thresholds(void);
void monitor_print_detected(void);

#endif
