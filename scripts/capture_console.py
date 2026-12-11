#!/usr/bin/env python3
"""Read the ST-LINK virtual COM port until the given duration elapses."""

import glob
import sys
import time

import serial


def find_port():
    matches = sorted(glob.glob("/dev/serial/by-id/usb-STMicroelectronics_STM32_STLink_*-if02"))
    if matches:
        return matches[0]
    return "/dev/ttyACM1"


def main():
    port = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] != "-" else find_port()
    out_path = sys.argv[2]
    duration = float(sys.argv[3]) if len(sys.argv) > 3 else 8.0

    ser = serial.Serial()
    ser.port = port
    ser.baudrate = 115200
    ser.bytesize = serial.EIGHTBITS
    ser.parity = serial.PARITY_NONE
    ser.stopbits = serial.STOPBITS_ONE
    ser.timeout = 0.2
    ser.dsrdtr = False
    ser.rtscts = False
    ser.xonxoff = False
    ser.open()
    ser.dtr = False
    ser.rts = False

    end = time.monotonic() + duration
    with open(out_path, "wb") as out:
        while time.monotonic() < end:
            data = ser.read(4096)
            if data:
                out.write(data)
                out.flush()
    ser.close()


if __name__ == "__main__":
    main()
