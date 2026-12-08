#ifndef UART_H
#define UART_H

#include <stdint.h>

void uart_init(uint32_t baud_div);
void uart_putc(char c);
void uart_puts(const char *s);
void uart_puthex(uint32_t val);
void uart_putdec(uint32_t val);
int  uart_rx_ready(void);
char uart_getc_blocking(void);
int  uart_readline(char *buf, int max_len);

#endif
