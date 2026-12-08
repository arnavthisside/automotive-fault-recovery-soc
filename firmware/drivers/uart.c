#include "uart.h"
#include "register_map.h"

void uart_init(uint32_t baud_div) {
    UART_BAUD_DIV = baud_div;
    UART_CTRL = 0x01; /* Enable RX IRQ if needed */
}

void uart_putc(char c) {
    /* In simulation, sim_tx_valid_o captures every write immediately;
       on hardware, wait if TX is busy */
    while (UART_STATUS & UART_STS_TX_FULL) {
        /* spin */
    }
    UART_TX_DATA = (uint32_t)(uint8_t)c;
}

void uart_puts(const char *s) {
    while (*s) {
        if (*s == '\n') uart_putc('\r');
        uart_putc(*s++);
    }
}

void uart_puthex(uint32_t val) {
    static const char hex[] = "0123456789ABCDEF";
    uart_puts("0x");
    for (int i = 28; i >= 0; i -= 4) {
        uart_putc(hex[(val >> i) & 0xF]);
    }
}

void uart_putdec(uint32_t val) {
    char buf[12];
    int idx = 0;
    if (val == 0) {
        uart_putc('0');
        return;
    }
    while (val > 0 && idx < 11) {
        buf[idx++] = (char)('0' + (val % 10));
        val /= 10;
    }
    while (idx > 0) {
        uart_putc(buf[--idx]);
    }
}

int uart_rx_ready(void) {
    return (UART_STATUS & UART_STS_RX_VALID) ? 1 : 0;
}

char uart_getc_blocking(void) {
    while (!uart_rx_ready()) {}
    return (char)(UART_RX_DATA & 0xFF);
}

int uart_readline(char *buf, int max_len) {
    int i = 0;
    while (i < max_len - 1) {
        char c = uart_getc_blocking();
        if (c == '\r' || c == '\n') {
            uart_puts("\n");
            break;
        } else if (c == '\b' || c == 0x7F) {
            if (i > 0) {
                i--;
                uart_puts("\b \b");
            }
        } else {
            buf[i++] = c;
            uart_putc(c);
        }
    }
    buf[i] = '\0';
    return i;
}
