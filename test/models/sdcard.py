"""SDHC over SPI mode 0. Only use disposable disk images for writes."""
from binascii import crc_hqx
from collections import deque
from pathlib import Path


def crc7(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ (0x12 if crc & 128 else 0)) & 255
    return crc | 1 


class SDCard:
    def __init__(self, path, writable=False, busy=4):
        self.path = Path(path)
        size = self.path.stat().st_size
        if not size or size % 524288 or size > 2**41:
            raise ValueError("Размер образа должен быть кратен 512 КиБ и не больше 2 ТиБ")
        self.sectors = size // 512
        self.writable = writable
        self.busy = busy
        self.ready = self.app = self.crc = self.spi = False
        self.clocks = self.prev = 0
        self.out = deque()
        self.deselect()

    def deselect(self):
        self.out.clear()
        self.cmd = bytearray()
        self.data = None
        self.write = 0
        self.multi = False
        self.tx, self.rx, self.bits = 255, 0, 0

    def packet(self, data):
        self.out.extend(b"\xff\xfe" + data + crc_hqx(data, 0).to_bytes(2, "big"))

    def read_block(self):
        if self.lba >= self.sectors:
            self.out.append(0x08)
            self.multi = False
            return
        with self.path.open("rb") as f:
            f.seek(self.lba * 512)
            self.packet(f.read(512))
        self.lba += 1

    def write_byte(self, b):
        if self.data is None:
            if self.write == 25 and b == 0xfd:
                self.write = 0
                self.out.extend(bytes(self.busy))
            elif b == (0xfe if self.write == 24 else 0xfc):
                self.data = bytearray()
            return
        self.data.append(b)
        if len(self.data) < 514:
            return
        block = self.data[:512]
        token = 0x05
        if self.crc and crc_hqx(block, 0) != int.from_bytes(self.data[512:], "big"):
            token = 0x0b
        elif not self.writable or self.lba >= self.sectors:
            token = 0x0d
        else:
            with self.path.open("r+b") as f:
                f.seek(self.lba * 512)
                f.write(block)
            self.lba += 1
        self.out.append(token)
        self.out.extend(bytes(self.busy))
        self.data = None
        if self.write == 24:
            self.write = 0

    def command(self, p):
        n = p[0] & 63
        arg = int.from_bytes(p[1:5], "big")
        if not self.spi and (n != 0 or self.clocks < 74):
            return
        app, self.app = self.app, False
        r = int(not self.ready)
        self.out.append(255)
        if (self.crc or n in (0, 8)) and p[5] != crc7(p[:5]):
            self.out.append(r | 8)
        elif n == 0:
            self.spi, self.ready, self.crc = True, False, False
            self.out.append(1)
        elif n == 8:
            self.out.append(r)
            self.out.extend((arg & 0xfff).to_bytes(4, "big"))
        elif n == 55:
            self.app = True
            self.out.append(r)
        elif n == 41 and app:
            self.ready |= bool(arg & (1 << 30))
            self.out.append(int(not self.ready))
        elif n == 58:
            self.out.extend([r, 0xc0 if self.ready else 0, 255, 128, 0])
        elif n == 59:
            self.crc = bool(arg & 1)
            self.out.append(r)
        elif not self.ready:
            self.out.append(5)
        elif n == 9:
            csd = bytearray.fromhex("40 0e 00 32 5b 59 00 00 00 00 7f 80 0a 40 00")
            csd[7:10] = (self.sectors // 1024 - 1).to_bytes(3, "big")
            csd.append(crc7(csd))
            self.out.append(0)
            self.packet(csd)
        elif n == 12:
            self.multi = False
            self.out.extend([0, 0, 255])
        elif n == 16:
            self.out.append(0 if arg == 512 else 64)
        elif n in (17, 18, 24, 25):
            if arg >= self.sectors:
                self.out.append(0x20)
                return
            self.lba = arg
            self.out.append(0)
            if n in (17, 18):
                self.multi = n == 18
                self.read_block()
            else:
                self.write = n
        else:
            self.out.append(r | 4)

    def transfer(self, b):
        """Один байт по SPI. Возвращает одновременно принятый байт."""
        if self.multi and b == 0x4c and not self.cmd:
            self.out.clear()
            self.multi = False
        if self.out:
            return self.out.popleft()
        if self.write:
            self.write_byte(b)
        elif self.cmd or b & 0xc0 == 0x40:
            self.cmd.append(b)
            if len(self.cmd) == 6:
                self.command(self.cmd)
                self.cmd.clear()
        elif self.multi:
            self.read_block()
        return 255

    def step(self, cs_n, sck, mosi):
        """Вызывать после каждого такта RTL. Результат подать на MISO."""
        old, self.prev = self.prev, sck
        if cs_n:
            if not old and sck and mosi:
                self.clocks += 1
            self.deselect()
            return 1
        if not old and sck:
            self.rx = (self.rx << 1) | mosi
            self.bits += 1
        if old and not sck:
            if self.bits == 8:
                self.transfer(self.rx)
                self.rx = self.bits = 0
                self.tx = self.out[0] if self.out else 255
            else:
                self.tx = (self.tx << 1) & 255
        return self.tx >> 7
