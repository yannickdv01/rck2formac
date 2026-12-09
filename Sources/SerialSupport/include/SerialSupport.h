#ifndef RCK_SERIAL_SUPPORT_H
#define RCK_SERIAL_SUPPORT_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

int rck_serial_open(const char *path, uint32_t baud, int *error_out);
int rck_serial_set_baud(int descriptor, uint32_t baud, int *error_out);
int rck_serial_flush(int descriptor, int *error_out);
ssize_t rck_serial_write_all(
    int descriptor,
    const uint8_t *bytes,
    size_t count,
    int *error_out
);
ssize_t rck_serial_read(
    int descriptor,
    uint8_t *bytes,
    size_t capacity,
    int timeout_ms,
    int *error_out
);
int rck_serial_close(int descriptor, int *error_out);

#endif
