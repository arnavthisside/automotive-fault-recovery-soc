#ifndef REGISTER_MAP_H
#define REGISTER_MAP_H

#include <stdint.h>

/* ============================================================================
 * Memory Map Base Addresses
 * ============================================================================ */
#define ROM_BASE            0x00000000UL
#define SRAM_BASE           0x10000000UL
#define UART_BASE           0x20000000UL
#define TIMER_BASE          0x20001000UL
#define GPIO_BASE           0x20002000UL
#define REC_CTRL_BASE       0x40000000UL
#define POLICY_TBL_BASE     0x40001000UL
#define EVENT_LOGGER_BASE   0x40002000UL
#define MONITOR_BASE        0x40003000UL

/* ============================================================================
 * UART Registers (0x2000_0000)
 * ============================================================================ */
#define UART_TX_DATA        (*(volatile uint32_t *)(UART_BASE + 0x00))
#define UART_RX_DATA        (*(volatile uint32_t *)(UART_BASE + 0x04))
#define UART_STATUS         (*(volatile uint32_t *)(UART_BASE + 0x08))
#define UART_CTRL           (*(volatile uint32_t *)(UART_BASE + 0x0C))
#define UART_BAUD_DIV       (*(volatile uint32_t *)(UART_BASE + 0x10))

#define UART_STS_TX_FULL    (1U << 0)
#define UART_STS_TX_EMPTY   (1U << 1)
#define UART_STS_RX_VALID   (1U << 2)
#define UART_STS_RX_FULL    (1U << 3)

/* ============================================================================
 * Timer Registers (0x2000_1000)
 * ============================================================================ */
#define TIMER_COUNT         (*(volatile uint32_t *)(TIMER_BASE + 0x00))
#define TIMER_CMP           (*(volatile uint32_t *)(TIMER_BASE + 0x04))
#define TIMER_CTRL          (*(volatile uint32_t *)(TIMER_BASE + 0x08))
#define TIMER_STATUS        (*(volatile uint32_t *)(TIMER_BASE + 0x0C))

/* ============================================================================
 * GPIO Registers (0x2000_2000)
 * ============================================================================ */
#define GPIO_DATA_IN        (*(volatile uint32_t *)(GPIO_BASE + 0x00))
#define GPIO_DATA_OUT       (*(volatile uint32_t *)(GPIO_BASE + 0x04))
#define GPIO_DIR            (*(volatile uint32_t *)(GPIO_BASE + 0x08))
#define GPIO_FAULT_INJ_EN   (*(volatile uint32_t *)(GPIO_BASE + 0x0C))

/* ============================================================================
 * Recovery Controller Registers (0x4000_0000)
 * ============================================================================ */
#define REC_DEVICE_ID       (*(volatile uint32_t *)(REC_CTRL_BASE + 0x00))
#define REC_HW_VERSION      (*(volatile uint32_t *)(REC_CTRL_BASE + 0x04))
#define REC_GLOBAL_CTRL     (*(volatile uint32_t *)(REC_CTRL_BASE + 0x08))
#define REC_GLOBAL_STATUS   (*(volatile uint32_t *)(REC_CTRL_BASE + 0x0C))
#define REC_OP_MODE         (*(volatile uint32_t *)(REC_CTRL_BASE + 0x10))
#define REC_ACTIVE_FAULT    (*(volatile uint32_t *)(REC_CTRL_BASE + 0x14))
#define REC_ACTION          (*(volatile uint32_t *)(REC_CTRL_BASE + 0x18))
#define REC_CH_HEALTH       (*(volatile uint32_t *)(REC_CTRL_BASE + 0x1C))
#define REC_CH_ISOLATION    (*(volatile uint32_t *)(REC_CTRL_BASE + 0x20))
#define REC_REDUNDANCY_SEL  (*(volatile uint32_t *)(REC_CTRL_BASE + 0x24))
#define REC_DERATING_STS    (*(volatile uint32_t *)(REC_CTRL_BASE + 0x28))
#define REC_TIMEOUT         (*(volatile uint32_t *)(REC_CTRL_BASE + 0x2C))
#define REC_FAULT_INJECT    (*(volatile uint32_t *)(REC_CTRL_BASE + 0x30))
#define REC_FAULT_CLEAR     (*(volatile uint32_t *)(REC_CTRL_BASE + 0x34))
#define REC_INT_ENABLE      (*(volatile uint32_t *)(REC_CTRL_BASE + 0x38))
#define REC_INT_STATUS      (*(volatile uint32_t *)(REC_CTRL_BASE + 0x3C))
#define REC_FIFO_STATUS     (*(volatile uint32_t *)(REC_CTRL_BASE + 0x40))
#define REC_LATENCY         (*(volatile uint32_t *)(REC_CTRL_BASE + 0x44))
#define REC_TIMESTAMP_LO    (*(volatile uint32_t *)(REC_CTRL_BASE + 0x48))
#define REC_TIMESTAMP_HI    (*(volatile uint32_t *)(REC_CTRL_BASE + 0x4C))
#define REC_POLICY_COMMIT   (*(volatile uint32_t *)(REC_CTRL_BASE + 0x50))
#define REC_SW_RECONFIG_OUT (*(volatile uint32_t *)(REC_CTRL_BASE + 0x54))

/* ============================================================================
 * Policy Table Registers (0x4000_1000)
 * ============================================================================ */
#define POL_SEV_INFO        (*(volatile uint32_t *)(POLICY_TBL_BASE + 0x00))
#define POL_SEV_WARNING     (*(volatile uint32_t *)(POLICY_TBL_BASE + 0x04))
#define POL_SEV_MAJOR       (*(volatile uint32_t *)(POLICY_TBL_BASE + 0x08))
#define POL_SEV_CRITICAL    (*(volatile uint32_t *)(POLICY_TBL_BASE + 0x0C))
#define POL_FAULT_OVR(fid)  (*(volatile uint32_t *)(POLICY_TBL_BASE + 0x40 + ((uint32_t)(fid) << 2)))

/* ============================================================================
 * Event Logger Registers (0x4000_2000)
 * ============================================================================ */
#define LOG_CTRL            (*(volatile uint32_t *)(EVENT_LOGGER_BASE + 0x00))
#define LOG_STATUS          (*(volatile uint32_t *)(EVENT_LOGGER_BASE + 0x04))
#define LOG_RD_INDEX        (*(volatile uint32_t *)(EVENT_LOGGER_BASE + 0x08))
#define LOG_DATA_W0         (*(volatile uint32_t *)(EVENT_LOGGER_BASE + 0x0C))
#define LOG_DATA_W1         (*(volatile uint32_t *)(EVENT_LOGGER_BASE + 0x10))
#define LOG_DATA_W2         (*(volatile uint32_t *)(EVENT_LOGGER_BASE + 0x14))

/* ============================================================================
 * Constants & Enumerations
 * ============================================================================ */
#define DEVICE_ID_EXPECTED  0x41564652UL
#define CRIT_AUTH_KEY       0xA55AUL

/* Subsystems */
#define SUBSYS_MOTOR_DRIVE  0U
#define SUBSYS_SENSOR       1U
#define SUBSYS_BATTERY      2U
#define SUBSYS_COMM         3U

/* Severities */
#define SEV_INFO            0U
#define SEV_WARNING         1U
#define SEV_MAJOR           2U
#define SEV_CRITICAL        3U

/* Operating Modes */
#define MODE_NORMAL         0U
#define MODE_DEGRADED       1U
#define MODE_LIMP_HOME      2U
#define MODE_SAFE_SHUTDOWN  3U

/* Action Bits */
#define ACT_LOG_EVENT         (1U << 0)
#define ACT_ISOLATE_CHANNEL   (1U << 1)
#define ACT_SWITCH_REDUNDANT  (1U << 2)
#define ACT_APPLY_DERATING    (1U << 3)
#define ACT_CHANGE_MODE       (1U << 4)
#define ACT_DISABLE_SUBSYSTEM (1U << 5)
#define ACT_ASSERT_SAFE_STATE (1U << 6)

/* Fault IDs */
#define FLT_MTR_PRI_FAULT     0x01U
#define FLT_MTR_RED_FAULT     0x02U
#define FLT_MTR_OVERCURRENT   0x03U
#define FLT_MTR_OVERTEMP      0x04U
#define FLT_MTR_COMM_TIMEOUT  0x05U
#define FLT_MTR_PHASE_IMBAL   0x06U
#define FLT_MTR_OVERSPEED     0x07U

/* ============================================================================
 * Monitoring Domain Registers (0x4000_3000)
 * ============================================================================ */
#define MON_CTRL            (*(volatile uint32_t *)(MONITOR_BASE + 0x00))
#define MON_STATUS          (*(volatile uint32_t *)(MONITOR_BASE + 0x04))
#define MON_V_BUS           (*(volatile uint32_t *)(MONITOR_BASE + 0x08))
#define MON_I_PH_AB         (*(volatile uint32_t *)(MONITOR_BASE + 0x0C))
#define MON_I_PH_C          (*(volatile uint32_t *)(MONITOR_BASE + 0x10))
#define MON_SPEED_TEMP      (*(volatile uint32_t *)(MONITOR_BASE + 0x14))
#define MON_I_A_MS          (*(volatile uint32_t *)(MONITOR_BASE + 0x18))
#define MON_I_B_MS          (*(volatile uint32_t *)(MONITOR_BASE + 0x1C))
#define MON_I_C_MS          (*(volatile uint32_t *)(MONITOR_BASE + 0x20))
#define MON_PEAK_RMS        (*(volatile uint32_t *)(MONITOR_BASE + 0x24))
#define MON_FREQ_EST        (*(volatile uint32_t *)(MONITOR_BASE + 0x28))
#define MON_IMBALANCE       (*(volatile uint32_t *)(MONITOR_BASE + 0x2C))
#define MON_THRESH_V        (*(volatile uint32_t *)(MONITOR_BASE + 0x30))
#define MON_THRESH_I_SPD    (*(volatile uint32_t *)(MONITOR_BASE + 0x34))
#define MON_THRESH_TEMP     (*(volatile uint32_t *)(MONITOR_BASE + 0x38))
#define MON_THRESH_IMBAL    (*(volatile uint32_t *)(MONITOR_BASE + 0x3C))
#define MON_LAST_FAULT      (*(volatile uint32_t *)(MONITOR_BASE + 0x40))
#define MON_DET_TIMESTAMP   (*(volatile uint32_t *)(MONITOR_BASE + 0x44))
#define MON_DET_LATENCY     (*(volatile uint32_t *)(MONITOR_BASE + 0x48))
#define MON_EVENT_COUNT     (*(volatile uint32_t *)(MONITOR_BASE + 0x4C))

#define FLT_SNS_PRI_FAIL      0x10U
#define FLT_SNS_TIMEOUT       0x11U
#define FLT_SNS_OUT_OF_RANGE  0x12U
#define FLT_SNS_DISAGREE      0x13U
#define FLT_SNS_RED_FAIL      0x14U

#define FLT_BAT_OVERVOLT      0x20U
#define FLT_BAT_UNDERVOLT     0x21U
#define FLT_BAT_OVERTEMP      0x22U
#define FLT_BAT_OVERCURRENT   0x23U
#define FLT_BAT_COMM_FAIL     0x24U

#define FLT_COM_TIMEOUT       0x30U
#define FLT_COM_INVALID_MSG   0x31U
#define FLT_COM_PRI_FAIL      0x32U
#define FLT_COM_RED_FAIL      0x33U

#endif /* REGISTER_MAP_H */
