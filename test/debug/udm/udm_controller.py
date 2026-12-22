import cocotb
from cocotb.triggers import Timer


SYNC = 0x55
ESC = 0x5A

CHECK = 0x00
RESET = 0x80
NRESET = 0xC0

WRITE = 0x81
READ = 0x82
WRITE_NOINC = 0x83
READ_NOINC = 0x84


def encode(data):
    result = []

    for byte in data:
        if byte in (SYNC, ESC):
            result.append(ESC)

        result.append(byte)

    return result


def word(value):
    return value.to_bytes(4, "little")


class Bus:
    def __init__(self, dut):
        self.dut = dut
        self.memory = {}
        self.output = []
        self.pending = None
        self.transactions = []

    async def reset(self):
        d = self.dut

        d.clk_i.value = 0
        d.reset_i.value = 1
        d.rx_done_tick_i.value = 0
        d.rx_din_bi.value = 0
        d.tx_done_tick_i.value = 0
        d.bus_ack_i.value = 0
        d.bus_resp_i.value = 0
        d.bus_rdata_bi.value = 0

        await Timer(5, unit="ns")

        d.clk_i.value = 1

        await Timer(5, unit="ns")

        d.reset_i.value = 0

        await self.tick()

    async def tick(self):
        d = self.dut

        d.clk_i.value = 0

        req = int(d.bus_req_o.value)
        tx_start = int(d.tx_start_o.value)

        d.bus_ack_i.value = req
        d.tx_done_tick_i.value = tx_start

        d.bus_resp_i.value = int(self.pending is not None)

        d.bus_rdata_bi.value = (
            self.pending if self.pending is not None else 0
        )

        self.pending = None

        if tx_start:
            self.output.append(int(d.tx_dout_bo.value))

        if req:
            addr = int(d.bus_addr_bo.value)
            we = int(d.bus_we_o.value)
            data = int(d.bus_wdata_bo.value)

            assert int(d.bus_be_bo.value) == 0xF

            self.transactions.append((we, addr, data))

            if we:
                self.memory[addr] = data
            else:
                self.pending = self.memory.get(addr, 0)

        await Timer(5, unit="ns")

        d.clk_i.value = 1

        await Timer(5, unit="ns")

    async def ticks(self, count):
        for _ in range(count):
            await self.tick()

    async def send_byte(self, value):
        self.dut.rx_din_bi.value = value
        self.dut.rx_done_tick_i.value = 1

        await self.tick()

        self.dut.rx_done_tick_i.value = 0

        await self.ticks(8)

    async def send(self, data):
        for byte in data:
            await self.send_byte(byte)

    async def write(self, addr, values):
        payload = word(addr)
        payload += word(len(values) * 4)

        for value in values:
            payload += word(value)

        await self.send(
            [SYNC, WRITE] + encode(payload)
        )

        await self.ticks(30)

    async def read(self, addr, count):
        payload = word(addr) + word(count * 4)

        await self.send(
            [SYNC, READ] + encode(payload)
        )

        await self.ticks(100)


@cocotb.test()
async def test_check(dut):
    bus = Bus(dut)

    await bus.reset()

    await bus.send([SYNC, CHECK])

    assert bus.output == [SYNC]


@cocotb.test()
async def test_reset_commands(dut):
    bus = Bus(dut)

    await bus.reset()

    await bus.send([SYNC, RESET])

    assert int(dut.rst_o.value) == 1

    await bus.send([SYNC, NRESET])

    assert int(dut.rst_o.value) == 0


@cocotb.test()
async def test_write_words(dut):
    bus = Bus(dut)

    await bus.reset()

    values = [
        0xDEADBEEF,
        0x12345678,
        0x555A0102,
    ]

    await bus.write(0x100, values)

    for i, value in enumerate(values):
        assert bus.memory[0x100 + i * 4] == value

    assert len(bus.transactions) == 3


@cocotb.test()
async def test_read_words(dut):
    bus = Bus(dut)

    await bus.reset()

    bus.memory[0x100] = 0x805A0155
    bus.memory[0x104] = 0x12345678

    await bus.read(0x100, 2)

    assert bus.output == [
        0x55,
        ESC, 0x01,
        ESC, 0x5A,
        ESC, 0x80,

        0x78,
        0x56,
        0x34,
        0x12,
    ]


@cocotb.test()
async def test_write_ack(dut):
    bus = Bus(dut)

    await bus.reset()

    await bus.write(0, [42])

    assert bus.memory[0] == 42

    assert bus.output == [0x00], (
        f"Expected raw write ACK 00, "
        f"received {bytes(bus.output).hex(' ')}"
    )
