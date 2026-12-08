# System & Architecture Diagrams (Editable Mermaid Source)

## 1. Dual-Domain SoC Architecture

```mermaid
flowchart TB
    subgraph DomainA["Domain A: RISC-V Control Domain (Supervisory Layer)"]
        CPU["PicoRV32 CPU (RV32I + IRQ)"]
        BRIDGE["AXI4-Lite Master Bridge"]
        IC["AXI4-Lite Interconnect"]
        ROM["Instruction ROM (32 KB)"]
        SRAM["Data SRAM (32 KB)"]
        UART["UART (115200 / Fast Sim)"]
        TMR["32-bit Timer"]
        GPIO["GPIO (Fault Injection)"]
        CPU <--> BRIDGE <--> IC
        IC <--> ROM
        IC <--> SRAM
        IC <--> UART
        IC <--> TMR
        IC <--> GPIO
    end

    subgraph DomainB["Domain B: Recovery Hardware Domain (Deterministic Layer)"]
        FEI["Fault Event Interface (Arbiter + Timestamp)"]
        FIFO["Fault Event FIFO (16-deep + Crit Bypass)"]
        PARSER["Event Parser & Validator"]
        SEV["Severity Classifier"]
        POL["Policy Lookup Engine (Shadow + Crit Lock)"]
        FSM["Recovery Decision FSM (13 States)"]
        RECFG["Reconfiguration Controller (Iso / BBM / Derate / Mode)"]
        LOG["Hardware Event Logger (64-entry Circular)"]
        IRQGEN["Interrupt Gen Unit (W1C)"]
        REGS["MMIO Register Bank"]
        FEI --> FIFO --> PARSER --> SEV --> POL --> FSM --> RECFG
        FSM --> LOG --> IRQGEN
        REGS <--> POL
        REGS <--> FSM
        REGS <--> LOG
    end

    subgraph Subsystems["EV Subsystems Demonstration Model"]
        MTR["Motor Drive (Pri / Red)"]
        SNS["Sensor Interface (Pri / Red)"]
        BAT["Battery Management"]
        COM["Comm Interface (Pri / Red)"]
    end

    IC <-->|MMIO 0x4000_0000..2FFF| REGS
    IRQGEN -->|rec_irq_o| CPU
    GPIO -->|gpio_fault| FEI
    RECFG <--> Subsystems
```

## 2. Recovery Decision FSM State Diagram

```mermaid
stateDiagram-v2
    [*] --> FSM_IDLE
    FSM_IDLE --> FSM_CAPTURE_EVENT : fifo_valid or crit_bypass
    FSM_CAPTURE_EVENT --> FSM_VALIDATE_EVENT
    FSM_VALIDATE_EVENT --> FSM_LOG_EVENT : invalid event
    FSM_VALIDATE_EVENT --> FSM_CLASSIFY_FAULT : valid event
    FSM_CLASSIFY_FAULT --> FSM_SAFE_STATE : is_critical
    FSM_CLASSIFY_FAULT --> FSM_LOOKUP_POLICY : non-critical
    FSM_LOOKUP_POLICY --> FSM_CHECK_CHANNEL_HEALTH
    FSM_CHECK_CHANNEL_HEALTH --> FSM_ESCALATE : red_needed & !red_healthy
    FSM_CHECK_CHANNEL_HEALTH --> FSM_SELECT_ACTION : ok
    FSM_SELECT_ACTION --> FSM_EXECUTE_RECOVERY
    FSM_EXECUTE_RECOVERY --> FSM_VERIFY_RECOVERY
    FSM_VERIFY_RECOVERY --> FSM_LOG_EVENT : reconfig_ack
    FSM_VERIFY_RECOVERY --> FSM_ESCALATE : timeout_cnt >= limit
    FSM_ESCALATE --> FSM_VERIFY_RECOVERY
    FSM_SAFE_STATE --> FSM_LOG_EVENT : reconfig_ack
    FSM_LOG_EVENT --> FSM_COMPLETE
    FSM_COMPLETE --> FSM_IDLE
```

## 3. Hardware–Software Interaction Sequence

```mermaid
sequenceDiagram
    participant Sub as EV Subsystem / Fault Src
    participant HW as Domain B (Recovery HW)
    participant CPU as Domain A (PicoRV32)

    Sub->>HW: Fault Event (valid/ready)
    Note over HW: Deterministic 6–10 cycle HW recovery
    HW->>Sub: Isolate / Switch Redundant / Derate / Safe-State
    HW->>HW: Write 96-bit Event Log Record
    HW->>CPU: Assert rec_irq_o
    CPU->>HW: Read REC_GLOBAL_STATUS & EVENT_LOGGER
    CPU->>HW: W1C REC_INT_STATUS
    Note over CPU: Even if CPU is stalled, HW recovery still completes!
```
