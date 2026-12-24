import struct
import time
from collections import deque

from vendor.udm.udm import udm


CTRL, STAT     = 0x10000, 0x10004
PC,   TOS      = 0x10008, 0x1000C
RX_D, RX_S     = 0x10018, 0x1001C
TX_D, TX_S     = 0x10020, 0x10024


class TimedUDM(udm):
    def connect(self, com_num, baudrate):
        super().connect(com_num, baudrate)
        self.ser.timeout = 3
        self.ser.write_timeout = 3


def run_hardware(binary, port, input_text="",
                 baud=115200, timeout=30):
    if not binary or len(binary) % 4:
        raise ValueError("Invalid program image")
    if len(binary) > 0x4000:
        raise ValueError("Program exceeds 16 KiB BSRAM")

    words    = [x[0] for x in struct.iter_unpack(">I", binary)]
    incoming = deque(map(ord, input_text))

    dev = TimedUDM(port, baud)
    try:
        dev.nrst()
        dev.wr32(CTRL, 0)
        if dev.rd32(CTRL) != 0:
            raise RuntimeError("CPU did not enter reset")

        dev.wrarr32(0, words)
        if dev.rdarr32(0, len(words)) != words:
            raise RuntimeError("RAM readback mismatch")

        if dev.rd32(STAT) & 4:
            raise RuntimeError("Debug bus fault during load")

        dev.wr32(CTRL, 1)
        deadline = time.monotonic() + timeout

        while time.monotonic() < deadline:
            status = dev.rd32(STAT)

            if status & 4:
                raise RuntimeError("Debug bus fault")

            if incoming and not (status & 2):
                if dev.rd32(RX_S) & 1:
                    dev.wr32(RX_D, incoming.popleft())

            if dev.rd32(TX_S) & 1:
                value = dev.rd32(TX_D)
                print(chr(value) if value <= 0x10FFFF
                      else f"[0x{value:08X}]",
                      end="", flush=True)
                continue

            if status & 2:
                print(f"\nHALT | PC={dev.rd32(PC)}"
                      f" | TOS={dev.rd32(TOS)}")
                return

            time.sleep(0.001)

        raise TimeoutError("CPU did not halt")

    except (Exception, KeyboardInterrupt):
        if dev.ser.is_open:
            try:
                dev.wr32(CTRL, 0)
            except Exception:
                pass
        raise

    finally:
        if dev.ser.is_open:
            dev.disconnect()