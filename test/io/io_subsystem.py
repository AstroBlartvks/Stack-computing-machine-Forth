"""Pin-level SPI and SDRAM bus checks. Each step is one rising system edge."""
import random
import cocotb
from cocotb.triggers import Timer

SPI0, SPI1 = 32, 48
BASE = 0x4000


def val(sig):
    return int(sig.value)


class Bench:
    def __init__(self, d, stream=b""):
        self.d = d
        self.mem = {}
        self.stream = stream
        self.card = None
        self.bits = [[], []]
        self.pending = None
        self.trace = []
        self.rng = random.Random(23)
        self.cpu_reads = 0
        self.delay = None

    async def reset(self):
        for name in "clk mm_wr mm_rd mm_addr mm_wdata cpu_req cpu_we cpu_addr cpu_wdata miso mem_done mem_rdata".split():
            getattr(self.d, name).value = 0
        self.d.rst.value = 1
        await Timer(5, unit="ns")
        self.d.clk.value = 1
        await Timer(5, unit="ns")
        self.d.clk.value = 0
        self.d.rst.value = 0
        await Timer(5, unit="ns")
        assert val(self.d.irq) == 0 and val(self.d.cs_n) == 3

    async def tick(self):
        d = self.d
        n = len(self.bits[0])
        b = self.stream[n//8] if n < len(self.stream)*8 else 255
        if self.card is not None:
            d.miso.value = self.card.step(val(d.cs_n)&1, val(d.sck)&1, val(d.mosi)&1)
        else:
            d.miso.value = (b >> (7-n%8)) & 1
        ack = False
        if val(d.mem_req):
            op = val(d.mem_addr), val(d.mem_we), val(d.mem_wdata)
            if self.pending is None:
                self.pending = op
                self.wait = self.delay if self.delay is not None else self.rng.randrange(6)
            assert op == self.pending, "bus changed while stalled"
            if self.wait:
                self.wait -= 1
            else:
                ack = True
                self.trace.append(op)
                addr, wr, data = op
                if wr:
                    self.mem[addr] = data
                d.mem_rdata.value = self.mem.get(addr, 0)
                self.pending = None
        else:
            assert self.pending is None, "bus request withdrawn"
        d.mem_done.value = int(ack)
        await Timer(5, unit="ns")
        old, pins = val(d.sck), val(d.mosi)
        if val(d.cpu_done):
            assert ack and val(d.cpu_req) and val(d.mem_addr) == val(d.cpu_addr)
            assert val(d.cpu_rdata) == self.mem[val(d.cpu_addr)]
            self.cpu_reads += 1
        result = val(d.mm_rdata)
        d.clk.value = 1
        await Timer(5, unit="ns")
        d.clk.value = 0
        for i in range(2):
            if (val(d.sck) & ~old) & (1 << i):
                self.bits[i].append((pins >> i) & 1)
        return result

    async def wr(self, reg, data):
        self.d.mm_addr.value = reg
        self.d.mm_wdata.value = data
        self.d.mm_wr.value = 1
        await self.tick()
        self.d.mm_wr.value = 0

    async def rd(self, reg):
        self.d.mm_addr.value = reg
        self.d.mm_rd.value = 1
        result = await self.tick()
        self.d.mm_rd.value = 0
        return result

    async def start(self, ch, src, dst, size, mode, irq=True):
        for i, x in enumerate([src, dst, size, mode*64+1+2*irq]):
            await self.wr(ch*16+i, x)

    async def until_irq(self, mask, budget=1000):
        for _ in range(budget):
            if val(self.d.irq) & mask == mask:
                return
            await self.tick()
        raise AssertionError("DMA timeout")

    def payload(self, i):
        bits = self.bits[i]
        assert len(bits) % 8 == 0
        return bytes(sum(bits[j+k] << (7-k) for k in range(8)) for j in range(0,len(bits),8))


@cocotb.test()
async def concurrent_sd_tft_cpu(d):
    source = random.Random(42).randbytes(1024)
    picture = random.Random(43).randbytes(1024)
    b = Bench(d, source)
    await b.reset()
    for i in range(0,1024,4):
        b.mem[i//4] = int.from_bytes(picture[i:i+4],"big")
    b.mem[999] = 0xfeed1234
    d.cpu_addr.value = 999
    d.cpu_req.value = 1
    for reg, control in [(SPI0,1),(SPI1,13)]:
        await b.wr(reg+1, 0)
        await b.wr(reg, control)
    assert val(d.cs_n) == 0 and val(d.dc) == 2
    await b.wr(SPI0+4,1024)
    await b.start(0,0,BASE+1024,1024,1)
    await b.start(1,BASE,0,1024,2)
    await b.until_irq(3,22000)
    assert b.cpu_reads > 1000
    assert b.payload(0) == bytes([255])*1024
    assert b.payload(1) == picture and val(d.sck) == 0
    assert b"".join(b.mem[i].to_bytes(4,"big") for i in range(256,512)) == source
    for reg in (0,16):
        assert await b.rd(reg+4) == 2 and await b.rd(reg+5) == 0
        await b.wr(reg+6,1)
        assert val(d.irq) == (2 if not reg else 0)


@cocotb.test()
async def fifo_full_pause_and_wrap(d):
    source = bytes(range(150))
    b = Bench(d,source)
    await b.reset()
    await b.wr(SPI0+1,0)
    await b.wr(SPI0,1)
    await b.wr(SPI0+4,150)
    for _ in range(2300):
        await b.tick()
    assert await b.rd(SPI0+3) >> 16 == 128
    assert len(b.bits[0]) == 128*8
    for i in range(150):
        for _ in range(22):
            if await b.rd(SPI0+3) & 2:
                break
        else:
            assert False
        assert await b.rd(SPI0+2) == i
    assert await b.rd(SPI0+3) == 5


@cocotb.test()
async def copy_round_robin_and_mask(d):
    b = Bench(d)
    await b.reset()
    b.mem.update({i:i+11 for i in range(64)})
    d.cpu_req.value = 1
    await b.start(0,BASE,BASE+256,256,0,False)
    await b.start(1,BASE,BASE+512,256,0)
    await b.until_irq(2,3000)
    for _ in range(40):
        await b.tick()
    assert val(d.irq) == 2 and await b.rd(4) == 2
    assert all(b.mem[i] == b.mem[64+i] == b.mem[128+i] for i in range(64))
    assert b.cpu_reads >= 128
    assert len([op for op in b.trace if op[1]]) == 128


@cocotb.test()
async def bad_commands_and_timeout(d):
    b = Bench(d)
    await b.reset()
    for src,dst,n,err in [(BASE,BASE,0,1),(BASE,BASE,3,1),(BASE+1,BASE,4,2),
                          (BASE,0x803ffc,8,2),(BASE,BASE+4,12,5),(BASE,BASE,0xfffffffc,2)]:
        await b.start(0,src,dst,n,0)
        assert val(d.irq) == 1 and await b.rd(7) == err
        await b.wr(6,1)
    await b.wr(9,8)
    await b.start(0,0,BASE,4,1)
    await b.until_irq(1,10)
    assert await b.rd(7) == 3 and not b.trace


@cocotb.test()
async def abort_during_memory_stall(d):
    b = Bench(d)
    await b.reset()
    b.delay = 12
    await b.start(0,BASE,BASE+4,4,0)
    await b.tick()
    await b.tick()
    assert b.pending
    await b.wr(3,1024)
    assert not val(d.irq)
    await b.until_irq(1,20)
    assert await b.rd(7) == 4 and len(b.trace) == 1 and not b.mem


@cocotb.test()
async def odd_tx_waits_for_wire(d):
    b = Bench(d)
    await b.reset()
    b.mem[0] = 0x12345678
    await b.wr(SPI1+1,2)
    await b.wr(SPI1,13)
    await b.start(1,BASE,0,3,2)
    await b.until_irq(2)
    assert b.payload(1) == bytes.fromhex("123456")
    assert await b.rd(SPI1+3) == 5 and val(d.sck) == 0


@cocotb.test()
async def manual_command_and_response(d):
    command = bytes.fromhex("400000000095ff")
    b = Bench(d, b"\xff"*6 + b"\x01")
    await b.reset()
    await b.wr(SPI0+1, 1)
    await b.wr(SPI0, 1)
    for x in command:
        await b.wr(SPI0+2,x)
    await b.wr(SPI0,3)  # cannot release CS mid-command
    assert val(d.cs_n) == 2
    for _ in range(250):
        if await b.rd(SPI0+3) & 4:
            break
    assert b.payload(0) == command
    assert [await b.rd(SPI0+2) for _ in command] == [255]*6+[1]
    await b.wr(SPI0,3)
    assert val(d.cs_n) == 3


@cocotb.test()
async def recover_and_copy_last_word(d):
    b = Bench(d)
    await b.reset()
    b.mem[0] = 0xabcdef01
    await b.start(0,BASE,0x804000,4,0)
    assert await b.rd(7) == 2
    await b.wr(1,0x803ffc)
    await b.wr(3,3)
    assert await b.rd(4) == 6 and not b.trace
    await b.wr(6,1)
    await b.wr(3,3)
    await b.until_irq(1)
    assert b.mem == {0:0xabcdef01,0x1fffff:0xabcdef01}
    assert await b.rd(7) == 0


@cocotb.test()
async def two_buffers_with_sector_framing(d):
    sectors = [random.Random(i).randbytes(512) for i in range(4)]
    stream = b"".join(b"\xfe" + data + b"\xab\xcd" for data in sectors)
    b = Bench(d, stream)
    await b.reset()
    await b.wr(SPI0+1, 0)
    await b.wr(SPI0, 1)
    await b.wr(SPI1+1, 0)
    await b.wr(SPI1, 13)

    async def manual_byte():
        await b.wr(SPI0+2, 255)
        for _ in range(30):
            if await b.rd(SPI0+3) & 2:
                return await b.rd(SPI0+2)
        raise AssertionError("manual byte timed out")

    for i in range(4):
        if i == 2:
            await b.start(1, BASE, 0, 1024, 2)
        assert await manual_byte() == 0xfe
        await b.wr(SPI0+4, 512)
        await b.start(0, 0, BASE + i*512, 512, 1)
        await b.until_irq(1, 10000)
        assert await b.rd(4) == 2
        await b.wr(6, 1)
        assert await manual_byte() == 0xab
        assert await manual_byte() == 0xcd
    await b.until_irq(2)
    assert b.payload(1) == sectors[0] + sectors[1]
    assert b"".join(b.mem[i].to_bytes(4,"big") for i in range(512)) == b"".join(sectors)


@cocotb.test()
async def sdcard_dma_roundtrip(d):
    from tempfile import TemporaryDirectory
    from pathlib import Path
    from binascii import crc_hqx
    from test.models.sdcard import SDCard, crc7

    b = Bench(d)
    await b.reset()

    async def xfer(byte=255):
        await b.wr(SPI0+2, byte)
        for _ in range(32):
            if await b.rd(SPI0+3) & 2:
                return await b.rd(SPI0+2)
        raise AssertionError("SPI byte timeout")

    async def command(n, arg=0):
        p = bytes([64+n]) + arg.to_bytes(4,"big")
        for byte in p+bytes([crc7(p)]):
            await xfer(byte)
        for _ in range(10):
            r = await xfer()
            if r < 128:
                return r
        raise AssertionError(f"CMD{n} timeout")

    with TemporaryDirectory() as tmp:
        img = Path(tmp)/"disk.img"
        img.write_bytes(bytes(524288))
        b.card = SDCard(img, writable=True)
        await b.wr(SPI0+1, 0)
        await b.wr(SPI0, 3)
        for _ in range(10):
            await xfer()
        await b.wr(SPI0, 1)
        assert await command(0) == 1
        assert await command(8,0x1aa) == 1
        assert bytes([await xfer() for _ in range(4)]) == bytes.fromhex("000001aa")
        assert await command(55) == 1
        assert await command(41,1<<30) == 0
        assert await command(58) == 0
        assert await xfer() == 0xc0
        for _ in range(3):
            await xfer()
        assert await command(59,1) == 0
        block = random.Random(72).randbytes(512)
        for i in range(128):
            b.mem[i] = int.from_bytes(block[i*4:i*4+4],"big")
        assert await command(24,2) == 0
        await xfer(0xfe)
        await b.wr(SPI0,5)
        await b.start(0, BASE,0,512,2)
        await b.until_irq(1,11000)
        await b.wr(6,1)
        await b.wr(SPI0,1)
        crc = crc_hqx(block,0).to_bytes(2,"big")
        for byte in crc:
            await xfer(byte)
        assert await xfer() == 5
        assert [await xfer() for _ in range(5)] == [0]*4+[255]
        assert img.read_bytes()[1024:1536] == block
        assert await command(17,2) == 0
        assert await xfer() == 255 and await xfer() == 0xfe
        await b.wr(SPI0+4,512)
        await b.start(0,0,BASE+512,512,1)
        await b.until_irq(1,11000)
        assert bytes([await xfer(), await xfer()]) == crc
        assert all(b.mem[i]==b.mem[128+i] for i in range(128))
