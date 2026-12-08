// =============================================================================
// File: fault_recovery_pkg.sv
// Description: Central SystemVerilog package for Automotive Fault Recovery &
//              Dynamic Reconfiguration SoC.
//              Defines standardized fault event structure, enumerations,
//              recovery policies, operating modes, and register offsets.
// =============================================================================

package fault_recovery_pkg;

    // -------------------------------------------------------------------------
    // System Parameters
    // -------------------------------------------------------------------------
    parameter int unsigned CLK_FREQ_HZ          = 50_000_000;
    parameter int unsigned NUM_SUBSYSTEMS       = 4;
    parameter int unsigned CHANNELS_PER_SUBSYS  = 2;
    parameter int unsigned FAULT_FIFO_DEPTH     = 16;
    parameter int unsigned EVENT_LOG_DEPTH      = 64;
    parameter int unsigned DEFAULT_TIMEOUT_CYC  = 32;
    parameter logic [15:0] CRIT_CLEAR_AUTH_KEY  = 16'hA55A;

    // Field Widths
    parameter int unsigned FAULT_ID_W   = 8;
    parameter int unsigned SUBSYS_ID_W  = 4;
    parameter int unsigned SEV_W        = 2;
    parameter int unsigned CH_ID_W      = 4;
    parameter int unsigned INFO_W       = 14;
    parameter int unsigned TS_W         = 32;

    // -------------------------------------------------------------------------
    // Subsystem IDs
    // -------------------------------------------------------------------------
    typedef enum logic [SUBSYS_ID_W-1:0] {
        SUBSYS_MOTOR_DRIVE = 4'h0,
        SUBSYS_SENSOR      = 4'h1,
        SUBSYS_BATTERY     = 4'h2,
        SUBSYS_COMM        = 4'h3,
        SUBSYS_INVALID     = 4'hF
    } subsys_id_e;

    // -------------------------------------------------------------------------
    // Severity Levels
    // -------------------------------------------------------------------------
    typedef enum logic [SEV_W-1:0] {
        SEV_INFO     = 2'd0,
        SEV_WARNING  = 2'd1,
        SEV_MAJOR    = 2'd2,
        SEV_CRITICAL = 2'd3
    } severity_e;

    // -------------------------------------------------------------------------
    // Operating Modes
    // -------------------------------------------------------------------------
    typedef enum logic [1:0] {
        MODE_NORMAL        = 2'd0,
        MODE_DEGRADED      = 2'd1,
        MODE_LIMP_HOME     = 2'd2,
        MODE_SAFE_SHUTDOWN = 2'd3
    } op_mode_e;

    // -------------------------------------------------------------------------
    // Derating Levels (Prototype Parameters)
    // -------------------------------------------------------------------------
    typedef enum logic [2:0] {
        DERATE_100 = 3'd0, // 100% normal
        DERATE_75  = 3'd1, // 75%
        DERATE_50  = 3'd2, // 50%
        DERATE_25  = 3'd3, // 25%
        DERATE_0   = 3'd4  // 0% disabled
    } derate_level_e;

    // -------------------------------------------------------------------------
    // Standardized Fault IDs (0x01 - 0x33)
    // -------------------------------------------------------------------------
    typedef enum logic [FAULT_ID_W-1:0] {
        FLT_NONE             = 8'h00,
        // Motor Drive Subsystem
        FLT_MTR_PRI_FAULT    = 8'h01,
        FLT_MTR_RED_FAULT    = 8'h02,
        FLT_MTR_OVERCURRENT  = 8'h03,
        FLT_MTR_OVERTEMP     = 8'h04,
        FLT_MTR_COMM_TIMEOUT = 8'h05,
        FLT_MTR_PHASE_IMBAL  = 8'h06,
        FLT_MTR_OVERSPEED    = 8'h07,
        // Sensor Subsystem
        FLT_SNS_PRI_FAIL     = 8'h10,
        FLT_SNS_TIMEOUT      = 8'h11,
        FLT_SNS_OUT_OF_RANGE = 8'h12,
        FLT_SNS_DISAGREE     = 8'h13,
        FLT_SNS_RED_FAIL     = 8'h14,
        // Battery Management Subsystem
        FLT_BAT_OVERVOLT     = 8'h20,
        FLT_BAT_UNDERVOLT    = 8'h21,
        FLT_BAT_OVERTEMP     = 8'h22,
        FLT_BAT_OVERCURRENT  = 8'h23,
        FLT_BAT_COMM_FAIL    = 8'h24,
        // Communication Subsystem
        FLT_COM_TIMEOUT      = 8'h30,
        FLT_COM_INVALID_MSG  = 8'h31,
        FLT_COM_PRI_FAIL     = 8'h32,
        FLT_COM_RED_FAIL     = 8'h33
    } fault_id_e;

    // -------------------------------------------------------------------------
    // Recovery Action Bitmask
    // -------------------------------------------------------------------------
    localparam logic [7:0] ACT_NONE              = 8'h00;
    localparam logic [7:0] ACT_LOG_EVENT         = 8'h01;
    localparam logic [7:0] ACT_ISOLATE_CHANNEL   = 8'h02;
    localparam logic [7:0] ACT_SWITCH_REDUNDANT  = 8'h04;
    localparam logic [7:0] ACT_APPLY_DERATING    = 8'h08;
    localparam logic [7:0] ACT_CHANGE_MODE       = 8'h10;
    localparam logic [7:0] ACT_DISABLE_SUBSYSTEM = 8'h20;
    localparam logic [7:0] ACT_ASSERT_SAFE_STATE = 8'h40;

    // -------------------------------------------------------------------------
    // Recovery Status Codes
    // -------------------------------------------------------------------------
    typedef enum logic [3:0] {
        REC_STS_OK              = 4'h0,
        REC_STS_RED_SWITCHED    = 4'h1,
        REC_STS_DERATED         = 4'h2,
        REC_STS_ESCALATED       = 4'h3,
        REC_STS_SAFE_STATE      = 4'h4,
        REC_STS_TIMEOUT         = 4'h5,
        REC_STS_INVALID_EVENT   = 4'h6,
        REC_STS_NO_REDUNDANT    = 4'h7
    } rec_status_e;

    // -------------------------------------------------------------------------
    // Recovery Decision FSM States
    // -------------------------------------------------------------------------
    typedef enum logic [3:0] {
        FSM_IDLE                 = 4'd0,
        FSM_CAPTURE_EVENT        = 4'd1,
        FSM_VALIDATE_EVENT       = 4'd2,
        FSM_CLASSIFY_FAULT       = 4'd3,
        FSM_LOOKUP_POLICY        = 4'd4,
        FSM_CHECK_CHANNEL_HEALTH = 4'd5,
        FSM_SELECT_ACTION        = 4'd6,
        FSM_EXECUTE_RECOVERY     = 4'd7,
        FSM_VERIFY_RECOVERY      = 4'd8,
        FSM_LOG_EVENT            = 4'd9,
        FSM_COMPLETE             = 4'd10,
        FSM_ESCALATE             = 4'd11,
        FSM_SAFE_STATE           = 4'd12
    } recovery_fsm_state_e;

    // -------------------------------------------------------------------------
    // Standardized Packed Fault Event Structure (65 bits total with valid)
    // -------------------------------------------------------------------------
    typedef struct packed {
        logic                    valid;
        logic [FAULT_ID_W-1:0]   fault_id;
        logic [SUBSYS_ID_W-1:0]  subsys_id;
        logic [SEV_W-1:0]        severity;
        logic [CH_ID_W-1:0]      channel_id;
        logic [INFO_W-1:0]       event_info;
        logic [TS_W-1:0]         timestamp;
    } fault_event_t;

    // -------------------------------------------------------------------------
    // Policy Entry Structure (32-bit packed)
    // -------------------------------------------------------------------------
    typedef struct packed {
        logic [15:0] reserved;
        logic        crit_lock;
        logic        escalate_if_no_red;
        logic        latch_fault;
        logic [1:0]  target_mode;
        logic [2:0]  target_derate;
        logic [7:0]  action_mask;
    } policy_entry_t;

    // -------------------------------------------------------------------------
    // Hardware Event Log Record (96 bits = 3 x 32-bit words)
    // -------------------------------------------------------------------------
    typedef struct packed {
        // Word 0 [95:64]
        logic [1:0]              channel_id;
        logic [1:0]              severity;
        logic [3:0]              subsys_id;
        logic [7:0]              fault_id;
        logic [15:0]             seq_num;
        // Word 1 [63:32]
        logic [31:0]             timestamp;
        // Word 2 [31:0]
        logic [15:0]             latency_cycles;
        logic [3:0]              rec_status;
        logic [1:0]              new_mode;
        logic [1:0]              prev_mode;
        logic [7:0]              action_mask;
    } event_log_entry_t;

    // -------------------------------------------------------------------------
    // Default Policy Constants
    // -------------------------------------------------------------------------
    localparam logic [31:0] DEFAULT_POLICY_INFO     = 32'h0000_0001;
    localparam logic [31:0] DEFAULT_POLICY_WARNING  = 32'h0000_0919;
    localparam logic [31:0] DEFAULT_POLICY_MAJOR    = 32'h0000_4917;
    localparam logic [31:0] DEFAULT_POLICY_CRITICAL = 32'h0000_FC7B;

    // -------------------------------------------------------------------------
    // Memory Map Base Addresses
    // -------------------------------------------------------------------------
    localparam logic [31:0] ADDR_ROM_BASE     = 32'h0000_0000;
    localparam logic [31:0] ADDR_SRAM_BASE    = 32'h1000_0000;
    localparam logic [31:0] ADDR_UART_BASE    = 32'h2000_0000;
    localparam logic [31:0] ADDR_TIMER_BASE   = 32'h2000_1000;
    localparam logic [31:0] ADDR_GPIO_BASE    = 32'h2000_2000;
    localparam logic [31:0] ADDR_REC_CTRL     = 32'h4000_0000;
    localparam logic [31:0] ADDR_POLICY_TBL   = 32'h4000_1000;
    localparam logic [31:0] ADDR_EVENT_LOGGER = 32'h4000_2000;
    localparam logic [31:0] ADDR_MONITOR_BASE = 32'h4000_3000;

    // Helper function: validate fault_id
    function automatic logic is_valid_fault_id(input logic [7:0] fid);
        case (fid)
            FLT_MTR_PRI_FAULT, FLT_MTR_RED_FAULT, FLT_MTR_OVERCURRENT,
            FLT_MTR_OVERTEMP, FLT_MTR_COMM_TIMEOUT,
            FLT_MTR_PHASE_IMBAL, FLT_MTR_OVERSPEED,
            FLT_SNS_PRI_FAIL, FLT_SNS_TIMEOUT, FLT_SNS_OUT_OF_RANGE,
            FLT_SNS_DISAGREE, FLT_SNS_RED_FAIL,
            FLT_BAT_OVERVOLT, FLT_BAT_UNDERVOLT, FLT_BAT_OVERTEMP,
            FLT_BAT_OVERCURRENT, FLT_BAT_COMM_FAIL,
            FLT_COM_TIMEOUT, FLT_COM_INVALID_MSG, FLT_COM_PRI_FAIL,
            FLT_COM_RED_FAIL:
                is_valid_fault_id = 1'b1;
            default:
                is_valid_fault_id = 1'b0;
        endcase
    endfunction

    // Helper function: expected subsystem for a given fault_id
    function automatic logic [3:0] expected_subsys_for_fault(input logic [7:0] fid);
        case (fid[7:4])
            4'h0: expected_subsys_for_fault = SUBSYS_MOTOR_DRIVE;
            4'h1: expected_subsys_for_fault = SUBSYS_SENSOR;
            4'h2: expected_subsys_for_fault = SUBSYS_BATTERY;
            4'h3: expected_subsys_for_fault = SUBSYS_COMM;
            default: expected_subsys_for_fault = SUBSYS_INVALID;
        endcase
    endfunction

endpackage
