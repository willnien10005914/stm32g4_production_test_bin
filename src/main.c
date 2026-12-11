#include <stdint.h>

#define RCC_BASE            0x40021000UL
#define RCC_AHB2ENR         (*(volatile uint32_t *)(RCC_BASE + 0x4CUL))
#define RCC_APB2ENR         (*(volatile uint32_t *)(RCC_BASE + 0x60UL))
#define RCC_AHB2ENR_GPIOAEN (1UL << 0)
#define RCC_APB2ENR_USART1EN (1UL << 14)

#define GPIOA_BASE          0x48000000UL
#define GPIOA_MODER         (*(volatile uint32_t *)(GPIOA_BASE + 0x00UL))
#define GPIOA_AFRH          (*(volatile uint32_t *)(GPIOA_BASE + 0x24UL))

#define USART1_BASE         0x40013800UL
#define USART1_CR1          (*(volatile uint32_t *)(USART1_BASE + 0x00UL))
#define USART1_BRR          (*(volatile uint32_t *)(USART1_BASE + 0x0CUL))
#define USART1_ISR          (*(volatile uint32_t *)(USART1_BASE + 0x1CUL))
#define USART1_TDR          (*(volatile uint32_t *)(USART1_BASE + 0x28UL))
#define USART_CR1_UE        (1UL << 0)
#define USART_CR1_TE        (1UL << 3)
#define USART_ISR_TC        (1UL << 6)
#define USART_ISR_TXE       (1UL << 7)

#define DBGMCU_IDCODE       (*(volatile uint32_t *)0xE0042000UL)
#define CPUID               (*(volatile uint32_t *)0xE000ED00UL)
#define PACKAGE_REG         (*(volatile uint16_t *)0x1FFF7500UL)
#define UID_BASE            0x1FFF7590UL
#define FLASHSIZE_REG       (*(volatile uint16_t *)0x1FFF75E0UL)

#define HSI_HZ              16000000UL
#define UART_BAUD           115200UL

static void uart_init(void) {
    RCC_AHB2ENR |= RCC_AHB2ENR_GPIOAEN;
    (void)RCC_AHB2ENR;
    RCC_APB2ENR |= RCC_APB2ENR_USART1EN;
    (void)RCC_APB2ENR;

    GPIOA_MODER &= ~((3UL << (9U * 2U)) | (3UL << (10U * 2U)));
    GPIOA_MODER |= (2UL << (9U * 2U)) | (2UL << (10U * 2U));

    GPIOA_AFRH &= ~((0xFUL << 4) | (0xFUL << 8));
    GPIOA_AFRH |= (7UL << 4) | (7UL << 8);

    USART1_CR1 = 0;
    USART1_BRR = (HSI_HZ + (UART_BAUD / 2U)) / UART_BAUD;
    USART1_CR1 = USART_CR1_UE | USART_CR1_TE;
}

static void uart_putc(char c) {
    while ((USART1_ISR & USART_ISR_TXE) == 0U) {
    }
    USART1_TDR = (uint8_t)c;
}

static void uart_puts(const char *s) {
    while (*s != '\0') {
        if (*s == '\n') {
            uart_putc('\r');
        }
        uart_putc(*s++);
    }
}

static void uart_flush(void) {
    while ((USART1_ISR & USART_ISR_TC) == 0U) {
    }
}

static void uart_put_hex_digit(uint32_t n) {
    uart_putc((n < 10U) ? (char)('0' + n) : (char)('A' + (n - 10U)));
}

static void uart_put_hex_raw(uint32_t value, uint32_t digits) {
    for (uint32_t i = digits; i > 0U; i--) {
        uint32_t shift = (i - 1U) * 4U;
        uart_put_hex_digit((value >> shift) & 0xFU);
    }
}

static void uart_put_hex(uint32_t value, uint32_t digits) {
    uart_puts("0x");
    uart_put_hex_raw(value, digits);
}

static uint32_t div10(uint32_t value) {
    uint32_t quotient = 0;
    uint32_t remainder = 0;

    for (int bit = 31; bit >= 0; bit--) {
        remainder = (remainder << 1) | ((value >> (uint32_t)bit) & 1U);
        if (remainder >= 10U) {
            remainder -= 10U;
            quotient |= 1UL << (uint32_t)bit;
        }
    }
    return quotient;
}

static uint32_t mod10(uint32_t value) {
    uint32_t remainder = 0;

    for (int bit = 31; bit >= 0; bit--) {
        remainder = (remainder << 1) | ((value >> (uint32_t)bit) & 1U);
        if (remainder >= 10U) {
            remainder -= 10U;
        }
    }
    return remainder;
}

static void uart_put_u32(uint32_t value) {
    char buf[10];
    int n = 0;

    if (value == 0U) {
        uart_putc('0');
        return;
    }
    while (value > 0U) {
        buf[n++] = (char)('0' + mod10(value));
        value = div10(value);
    }
    while (n > 0) {
        uart_putc(buf[--n]);
    }
}

static const char *package_name(uint32_t code) {
    switch (code) {
    case 0x00:
        return "LQFP64";
    case 0x01:
        return "WLCSP64";
    case 0x02:
        return "LQFP100/LQFP80";
    case 0x05:
        return "WLCSP81";
    case 0x07:
        return "LQFP128/UFBGA121";
    case 0x08:
        return "UFQFPN32";
    case 0x09:
        return "LQFP32";
    case 0x0A:
        return "UFQFPN48";
    case 0x0B:
        return "LQFP48";
    case 0x0C:
        return "WLCSP49";
    case 0x0D:
        return "UFBGA64";
    case 0x0E:
        return "TFBGA100";
    case 0x10:
        return "LQFP48_EBIKE";
    case 0x11:
        return "LQFP80";
    default:
        return "UNKNOWN";
    }
}

static void delay_ms(uint32_t ms) {
    for (uint32_t tick = 0; tick < ms; tick++) {
        for (volatile uint32_t i = 0; i < 4000U; i++) {
            __asm__ volatile("nop");
        }
    }
}

static void report(void) {
    uint32_t idcode = DBGMCU_IDCODE;
    uint32_t cpuid = CPUID;
    uint32_t dev_id = idcode & 0x0FFFUL;
    uint32_t rev_id = (idcode >> 16) & 0xFFFFUL;
    uint32_t flash_kb = FLASHSIZE_REG;
    uint32_t package = PACKAGE_REG & 0x1FUL;
    uint32_t uid0 = *(volatile uint32_t *)(UID_BASE + 0U);
    uint32_t uid1 = *(volatile uint32_t *)(UID_BASE + 4U);
    uint32_t uid2 = *(volatile uint32_t *)(UID_BASE + 8U);
    uint32_t partno = (cpuid >> 4) & 0xFFFUL;
    const char *chip = "UNKNOWN";
    const char *g474 = "NO";
    uint32_t sram_kb = 0;
    uint32_t ccm_kb = 0;
    int known = 0;
    int pass = 0;

    if (dev_id == 0x468UL) {
        chip = "STM32G431/STM32G441";
        g474 = "NO";
        sram_kb = 32;
        ccm_kb = 10;
        known = 1;
    } else if (dev_id == 0x469UL) {
        chip = "STM32G471/STM32G473/STM32G474/STM32G483/STM32G484";
        g474 = "FAMILY";
        sram_kb = 128;
        ccm_kb = 32;
        known = 1;
    } else if (dev_id == 0x479UL) {
        chip = "STM32G491/STM32G4A1";
        g474 = "NO";
        sram_kb = 112;
        ccm_kb = 0;
        known = 1;
    }

    pass = known && (flash_kb >= 16U) && (flash_kb <= 2048U);

    uart_puts("\n==== XU6 PRODUCTION PREBURN BEGIN ====\n");
    uart_puts("PROJECT: xu6\n");
    uart_puts("BOARD: EVSPIN32G4\n");
    uart_puts("CONSOLE: USART1 PA9/PA10 115200 8N1\n");
    uart_puts("CPUID: ");
    uart_put_hex(cpuid, 8);
    uart_puts("\nCORE: ");
    uart_puts(partno == 0xC24UL ? "Cortex-M4" : "UNKNOWN");
    uart_puts("\nDEV_ID: ");
    uart_put_hex(dev_id, 4);
    uart_puts("\nREV_ID: ");
    uart_put_hex(rev_id, 4);
    uart_puts("\nCHIP_DETAIL: ");
    uart_puts(chip);
    uart_puts("\nIS_STM32G474: ");
    uart_puts(g474);
    uart_puts("\nFLASH_SIZE_KB: ");
    uart_put_u32(flash_kb);
    uart_puts("\nSRAM_SIZE_KB: ");
    uart_put_u32(sram_kb);
    uart_puts("\nCCM_SIZE_KB: ");
    if (ccm_kb == 0U) {
        uart_puts("NA");
    } else {
        uart_put_u32(ccm_kb);
    }
    uart_puts("\nPACKAGE_CODE: ");
    uart_put_hex(package, 2);
    uart_puts("\nPACKAGE: ");
    uart_puts(package_name(package));
    uart_puts("\nUID: ");
    uart_put_hex_raw(uid0, 8);
    uart_put_hex_raw(uid1, 8);
    uart_put_hex_raw(uid2, 8);
    uart_puts("\nBOARD_EXPECT: STSPIN32G4 integrates STM32G431 128KB Flash 32KB SRAM\n");
    uart_puts("PREBURN_RESULT: ");
    uart_puts(pass ? "PASS" : "FAIL");
    uart_puts("\n==== XU6 PRODUCTION PREBURN ");
    uart_puts(pass ? "PASS" : "FAIL");
    uart_puts(" ====\n");
    uart_flush();
}

int main(void) {
    uart_init();
    delay_ms(50);

    for (;;) {
        report();
        delay_ms(800);
    }
}
