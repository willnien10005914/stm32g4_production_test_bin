TOOLCHAIN ?=
ifeq ($(TOOLCHAIN),)
  GCC_PATH := $(shell command -v arm-none-eabi-gcc 2>/dev/null)
  ifneq ($(GCC_PATH),)
    TOOLCHAIN := $(dir $(realpath $(GCC_PATH)))
  endif
endif
CC := $(TOOLCHAIN)arm-none-eabi-gcc
OBJCOPY := $(TOOLCHAIN)arm-none-eabi-objcopy
SIZE := $(TOOLCHAIN)arm-none-eabi-size

BUILD := build
TARGET := $(BUILD)/xu6

CFLAGS := -mcpu=cortex-m4 -mthumb -mfloat-abi=soft -Os -ffreestanding \
	-fno-builtin -ffunction-sections -fdata-sections -Wall -Wextra -g \
	-fno-strict-aliasing
LDFLAGS := -T linker/stm32g4.ld -nostdlib -Wl,--gc-sections -Wl,-Map=$(TARGET).map

SRCS := src/startup.c src/main.c

.PHONY: all clean

all: $(TARGET).bin $(TARGET).elf
	$(SIZE) $(TARGET).elf

$(BUILD):
	mkdir -p $(BUILD)

$(TARGET).elf: $(SRCS) linker/stm32g4.ld | $(BUILD)
	$(CC) $(CFLAGS) $(SRCS) $(LDFLAGS) -o $@

$(TARGET).bin: $(TARGET).elf
	$(OBJCOPY) -O binary $< $@

clean:
	rm -rf $(BUILD)
