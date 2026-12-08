/* Startup & PicoRV32 Interrupt Vector for RV32I */
.section .vectors, "ax"
.global _reset_vector

_reset_vector:
    j _start
    nop
    nop
    nop

/* 0x0000_0010: PicoRV32 IRQ Vector (PROGADDR_IRQ) */
_irq_vector:
    /* Save q0 (x1/ra) and caller-saved regs onto stack */
    /* PicoRV32 custom instructions:
       setq reg, qreg: .word ...
       Using standard ABI: save x1, x5-x7, x10-x17, x28-x31 */
    addi sp, sp, -64
    sw x1,  0(sp)
    sw x5,  4(sp)
    sw x6,  8(sp)
    sw x7,  12(sp)
    sw x10, 16(sp)
    sw x11, 20(sp)
    sw x12, 24(sp)
    sw x13, 28(sp)
    sw x14, 32(sp)
    sw x15, 36(sp)
    sw x16, 40(sp)
    sw x17, 44(sp)
    sw x28, 48(sp)
    sw x29, 52(sp)
    sw x30, 56(sp)
    sw x31, 60(sp)

    /* getq a0, q1 (IRQ pending bitmask) -> custom0 rd=a0, rs1=q1: 0x0000250b */
    .word 0x0080250b
    jal ra, irq_handler

    lw x1,  0(sp)
    lw x5,  4(sp)
    lw x6,  8(sp)
    lw x7,  12(sp)
    lw x10, 16(sp)
    lw x11, 20(sp)
    lw x12, 24(sp)
    lw x13, 28(sp)
    lw x14, 32(sp)
    lw x15, 36(sp)
    lw x16, 40(sp)
    lw x17, 44(sp)
    lw x28, 48(sp)
    lw x29, 52(sp)
    lw x30, 56(sp)
    lw x31, 60(sp)
    addi sp, sp, 64

    /* retirq: 0x0400000b */
    .word 0x0400000b

.section .text
.global _start
.global picorv32_set_irq_mask

_start:
    la sp, _stack_top

    /* Copy .data from ROM (_sidata) to RAM (_sdata.._edata) */
    la t0, _sidata
    la t1, _sdata
    la t2, _edata
1:
    bge t1, t2, 2f
    lw t3, 0(t0)
    sw t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    j 1b
2:
    /* Zero .bss (_sbss.._ebss) */
    la t1, _sbss
    la t2, _ebss
3:
    bge t1, t2, 4f
    sw zero, 0(t1)
    addi t1, t1, 4
    j 3b
4:
    jal ra, main
5:
    j 5b

/* uint32_t picorv32_set_irq_mask(uint32_t mask) */
/* maskirq a0, a0 -> 0x0605250b (custom0 rd=a0(10), funct3=2, rs1=a0(10), funct7=3) */
picorv32_set_irq_mask:
    .word 0x0605250b
    ret
