CROSS_COMPILE ?= riscv-none-elf-
CC      := $(CROSS_COMPILE)gcc
OBJCOPY := $(CROSS_COMPILE)objcopy
OBJDUMP := $(CROSS_COMPILE)objdump
SIZE    := $(CROSS_COMPILE)size

CFLAGS_BASE := -march=rv32i -mabi=ilp32 -Os -Wall -Wextra -ffreestanding -nostdlib -Ifirmware/include
LDFLAGS     := -T firmware/linker.ld -nostdlib -lgcc

BUILD_DIR := firmware/build
SRCS_ASM  := firmware/startup/start.S
SRCS_C    := firmware/drivers/uart.c firmware/drivers/recovery.c firmware/src/main.c

.PHONY: all fpga clean

all: $(BUILD_DIR)/firmware.elf $(BUILD_DIR)/firmware.bin $(BUILD_DIR)/firmware.hex $(BUILD_DIR)/firmware_sim.mem fpga

fpga: $(BUILD_DIR)/firmware_fpga.elf $(BUILD_DIR)/firmware_fpga.bin $(BUILD_DIR)/firmware_fpga.mem

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/firmware.elf: $(SRCS_ASM) $(SRCS_C) firmware/linker.ld | $(BUILD_DIR)
	$(CC) $(CFLAGS_BASE) -DSIM_FAST_UART $(SRCS_ASM) $(SRCS_C) $(LDFLAGS) -Wl,-Map=$(BUILD_DIR)/firmware_sim.map -o $@
	$(OBJDUMP) -d $@ > $(BUILD_DIR)/firmware_sim.lst
	$(SIZE) $@

$(BUILD_DIR)/firmware.bin: $(BUILD_DIR)/firmware.elf
	$(OBJCOPY) -O binary $< $@

$(BUILD_DIR)/firmware.hex: $(BUILD_DIR)/firmware.bin
	python3 -c "data=open('$<','rb').read(); data+=b'\x00'*((4-len(data)%4)%4); open('$@','w').write('\n'.join(f'{int.from_bytes(data[i:i+4],\"little\"):08x}' for i in range(0,len(data),4))+'\n')"

$(BUILD_DIR)/firmware_sim.mem: $(BUILD_DIR)/firmware.hex
	cp $< $@

$(BUILD_DIR)/firmware_fpga.elf: $(SRCS_ASM) $(SRCS_C) firmware/linker.ld | $(BUILD_DIR)
	$(CC) $(CFLAGS_BASE) $(SRCS_ASM) $(SRCS_C) $(LDFLAGS) -Wl,-Map=$(BUILD_DIR)/firmware_fpga.map -o $@
	$(OBJDUMP) -d $@ > $(BUILD_DIR)/firmware_fpga.lst
	$(SIZE) $@

$(BUILD_DIR)/firmware_fpga.bin: $(BUILD_DIR)/firmware_fpga.elf
	$(OBJCOPY) -O binary $< $@

$(BUILD_DIR)/firmware_fpga.mem: $(BUILD_DIR)/firmware_fpga.bin
	python3 -c "data=open('$<','rb').read(); data+=b'\x00'*((4-len(data)%4)%4); open('$@','w').write('\n'.join(f'{int.from_bytes(data[i:i+4],\"little\"):08x}' for i in range(0,len(data),4))+'\n')"

clean:
	rm -rf $(BUILD_DIR)
