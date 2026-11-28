#!/usr/bin/python3
"""Wake the Phosh display from the mido's built-in volume buttons."""

import logging
import os
import selectors
import struct
import subprocess
from contextlib import ExitStack

DEVICES = (
    ("/dev/input/by-path/platform-gpio-keys-event", 115),  # KEY_VOLUMEUP
    ("/dev/input/by-path/platform-200f000.spmi-platform-200f000.spmi:pmic@0:pon@800:resin-event", 114),  # KEY_VOLUMEDOWN
)
INPUT_EVENT = struct.Struct("@llHHi")  # Native struct input_event on aarch64.
EV_SYN, EV_KEY = 0, 1
SYN_REPORT, SYN_DROPPED = 0, 3
DISPLAY_BUS = "org.gnome.Mutter.DisplayConfig"
DISPLAY_OBJECT = "/org/gnome/Mutter/DisplayConfig"
DISPLAY_PROPERTY = "PowerSaveMode"
BUSCTL = ("/usr/bin/busctl", "--user", "--no-pager", "--timeout=2s")


def wake_display():
    """Turn the output on without touching the screen locker or login session."""
    address = (DISPLAY_BUS, DISPLAY_OBJECT, DISPLAY_BUS, DISPLAY_PROPERTY)
    try:
        result = subprocess.run(
            (*BUSCTL, "get-property", *address),
            check=True, capture_output=True, text=True, timeout=3,
        )
        # 1, 2 and 3 are standby, suspend and off (output states, not system sleep).
        if result.stdout.split() not in (["i", "1"], ["i", "2"], ["i", "3"]):
            return
        subprocess.run(
            (*BUSCTL, "set-property", *address, "i", "0"),
            check=True, capture_output=True, text=True, timeout=3,
        )
        logging.info("Woke the Phosh display with a volume key")
    except (subprocess.SubprocessError, OSError) as exc:
        logging.warning("Could not wake the Phosh display: %s", exc)


class VolumeButton:
    def __init__(self, code):
        self.code = code
        self.dropped = False

    def pressed(self, data):
        wake = False
        for _, _, kind, code, value in INPUT_EVENT.iter_unpack(data):
            if kind == EV_SYN and code == SYN_DROPPED:
                self.dropped = True
                wake = False
            elif self.dropped:
                if kind == EV_SYN and code == SYN_REPORT:
                    self.dropped = False
            elif kind == EV_KEY and code == self.code and value == 1:
                wake = True
        return wake


def main():
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    try:
        with ExitStack() as stack:
            selector = stack.enter_context(selectors.DefaultSelector())
            for path, code in DEVICES:
                fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
                stack.callback(os.close, fd)
                # Never EVIOCGRAB: Phosh must still get normal volume events.
                selector.register(fd, selectors.EVENT_READ, VolumeButton(code))
            logging.info("Listening for the mido volume buttons")
            while True:
                wake = False
                for key, _ in selector.select():
                    try:
                        data = os.read(key.fd, INPUT_EVENT.size * 64)
                    except BlockingIOError:
                        continue
                    if not data:
                        raise OSError("volume input device disconnected")
                    wake |= key.data.pressed(data)
                if wake:
                    wake_display()
    except OSError as exc:
        logging.error("Volume input unavailable: %s", exc)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
