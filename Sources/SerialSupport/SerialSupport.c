#include "SerialSupport.h"

#include <IOKit/serial/ioss.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <termios.h>
#include <unistd.h>

static void rck_set_error(int *error_out) {
    if (error_out != NULL) {
        *error_out = errno;
    }
}

int rck_serial_set_baud(int descriptor, uint32_t baud, int *error_out) {
    speed_t speed = (speed_t)baud;
    if (ioctl(descriptor, IOSSIOSPEED, &speed) == -1) {
        rck_set_error(error_out);
        return -1;
    }
    return 0;
}

int rck_serial_open(const char *path, uint32_t baud, int *error_out) {
    int descriptor = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK);
    if (descriptor == -1) {
        rck_set_error(error_out);
        return -1;
    }

    int flags = fcntl(descriptor, F_GETFL);
    if (flags == -1 || fcntl(descriptor, F_SETFL, flags & ~O_NONBLOCK) == -1) {
        rck_set_error(error_out);
        close(descriptor);
        return -1;
    }

    struct termios settings;
    if (tcgetattr(descriptor, &settings) == -1) {
        rck_set_error(error_out);
        close(descriptor);
        return -1;
    }

    cfmakeraw(&settings);
    settings.c_cflag |= CLOCAL | CREAD | CS8;
    settings.c_cflag &= ~(PARENB | CSTOPB | CSIZE | CRTSCTS);
    settings.c_cflag |= CS8;
    settings.c_cc[VMIN] = 0;
    settings.c_cc[VTIME] = 0;

    if (tcsetattr(descriptor, TCSANOW, &settings) == -1) {
        rck_set_error(error_out);
        close(descriptor);
        return -1;
    }

    if (rck_serial_set_baud(descriptor, baud, error_out) == -1) {
        close(descriptor);
        return -1;
    }

    unsigned long latency_microseconds = 1000;
    (void)ioctl(descriptor, IOSSDATALAT, &latency_microseconds);

    int dtr = TIOCM_DTR;
    (void)ioctl(descriptor, TIOCMBIS, &dtr);
    int rts = TIOCM_RTS;
    (void)ioctl(descriptor, TIOCMBIC, &rts);

    if (tcflush(descriptor, TCIOFLUSH) == -1) {
        rck_set_error(error_out);
        close(descriptor);
        return -1;
    }

    return descriptor;
}

int rck_serial_flush(int descriptor, int *error_out) {
    if (tcdrain(descriptor) == -1) {
        rck_set_error(error_out);
        return -1;
    }
    return 0;
}

ssize_t rck_serial_write_all(
    int descriptor,
    const uint8_t *bytes,
    size_t count,
    int *error_out
) {
    size_t written = 0;
    while (written < count) {
        ssize_t result = write(descriptor, bytes + written, count - written);
        if (result > 0) {
            written += (size_t)result;
            continue;
        }
        if (result == -1 && errno == EINTR) {
            continue;
        }
        rck_set_error(error_out);
        return -1;
    }
    return (ssize_t)written;
}

ssize_t rck_serial_read(
    int descriptor,
    uint8_t *bytes,
    size_t capacity,
    int timeout_ms,
    int *error_out
) {
    fd_set read_set;
    FD_ZERO(&read_set);
    FD_SET(descriptor, &read_set);

    struct timeval timeout;
    timeout.tv_sec = timeout_ms / 1000;
    timeout.tv_usec = (timeout_ms % 1000) * 1000;

    int selected;
    do {
        selected = select(descriptor + 1, &read_set, NULL, NULL, &timeout);
    } while (selected == -1 && errno == EINTR);

    if (selected == 0) {
        return 0;
    }
    if (selected == -1) {
        rck_set_error(error_out);
        return -1;
    }

    ssize_t result;
    do {
        result = read(descriptor, bytes, capacity);
    } while (result == -1 && errno == EINTR);

    if (result == -1) {
        rck_set_error(error_out);
    }
    return result;
}

int rck_serial_close(int descriptor, int *error_out) {
    if (close(descriptor) == -1) {
        rck_set_error(error_out);
        return -1;
    }
    return 0;
}
