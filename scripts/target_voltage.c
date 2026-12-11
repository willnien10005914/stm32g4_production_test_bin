#include <stdio.h>

#include <stlink.h>
#include <logging.h>

stlink_t *stlink_open_usb(enum ugly_loglevel verbose, enum connect_type connect,
                          char serial[STLINK_SERIAL_BUFFER_SIZE], int32_t freq);

int main(void) {
    stlink_t *sl;
    int32_t millivolts;

    ugly_init(UERROR);
    sl = stlink_open_usb(UERROR, CONNECT_HOT_PLUG, NULL, 480);
    if (sl == NULL) {
        fprintf(stderr, "stlink_open_failed\n");
        return 1;
    }
    millivolts = stlink_target_voltage(sl);
    printf("%d\n", millivolts);
    stlink_close(sl);
    return 0;
}
