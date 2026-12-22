import struct
from collections import deque

import cocotb
from cocotb.triggers import Timer

from compiler.translator import translate
from compiler.isa import to_bytes


BIT_CYCLES = 64

SYNC = 0x55
ESC = 0x5A

CTRL = 0x10000
STAT = 0x10004

PC = 0x10008
TOS = 0x1000C

RX_D = 0x10018
RX_S = 0x1001C

TX_D = 0x10020
TX_S = 0x10024


def encode(data):
    result = []

    for byte in data:
        if byte in (SYNC, ESC):
            result.append(ESC)

        result.append(byte)

    return result


def word(value):
    return value.to_bytes(4, "little")


class UART:
    def __init__(self, dut):
        self.dut = dut

        self.received = deque()

        self.rx_active = False
        self.rx_age = 0
        self.rx_value = 0

    async def tick(self):
        d = self.dut

        d.clk.value = 0

        await Timer(5, unit="ns")

        d.clk.value = 1

        await Timer(5, unit="ns")

        bit = int(d.uart_tx.value)

        if not self.rx_active:
            if bit == 0:
                self.rx_active = True
                self.rx_age = 0
                self.rx_value = 0

            return

        self.rx_age += 1

        for i in range(8):
            sample = BIT_CYCLES + BIT_CYCLES // 2
            sample += i * BIT_CYCLES

            if self.rx_age == sample:
                self.rx_value |= bit << i

        if self.rx_age == 9 * BIT_CYCLES + BIT_CYCLES // 2:
            assert bit == 1, "Invalid UART stop bit"

            self.received.append(self.rx_value)

            self.rx_active = False

    async def ticks(self, count):
        for _ in range(count):
            await self.tick()

    async def reset(self):
        d = self.dut

        d.clk.value = 0
        d.rst.value = 1
        d.uart_rx.value = 1

        await self.ticks(5)

        d.rst.value = 0

        self.received.clear()
        self.rx_active = False

        await self.ticks(5)

    async def send_bit(self, bit):
        self.dut.uart_rx.value = bit

        await self.ticks(BIT_CYCLES)

    async def send_byte(self, value):
        await self.send_bit(0)

        for i in range(8):
            await self.send_bit((value >> i) & 1)

        await self.send_bit(1)

    async def send(self, data):
        for byte in data:
            await self.send_byte(byte)

    async def recv(self):
        for _ in range(BIT_CYCLES * 50):
            if self.received:
                return self.received.popleft()

            await self.tick()

        raise AssertionError("UART response timeout")

    async def recv_data(self):
        value = await self.recv()

        if value == ESC:
            return await self.recv()

        assert value not in (0x01, 0x02), (
            f"UDM bus error: {value:#04x}"
        )

        return value

    async def check(self):
        await self.send([SYNC, 0x00])

        assert await self.recv() == SYNC

    async def write_words(self, addr, values):
        payload = word(addr)
        payload += word(len(values) * 4)

        for value in values:
            payload += word(value)

        await self.send(
            [SYNC, 0x81] + encode(payload)
        )

        ack = await self.recv()

        if ack == ESC:
            self.dut._log.warning(
                "UDM returned escaped write ACK"
            )

            ack = await self.recv()

        assert ack == 0

    async def read_words(self, addr, count):
        payload = word(addr) + word(count * 4)

        await self.send(
            [SYNC, 0x82] + encode(payload)
        )

        result = []

        for _ in range(count):
            data = []

            for _ in range(4):
                data.append(await self.recv_data())

            result.append(
                int.from_bytes(bytes(data), "little")
            )

        return result

    async def write32(self, addr, value):
        await self.write_words(addr, [value])

    async def read32(self, addr):
        return (await self.read_words(addr, 1))[0]

    async def load(self, source, runtime=False):
        await self.write32(CTRL, 0)

        binary = to_bytes(
            translate(
                source,
                include_runtime=runtime,
            )
        )

        words = [
            value
            for (value,) in struct.iter_unpack(">I", binary)
        ]

        await self.write_words(0, words)

        assert await self.read_words(0, len(words)) == words

    async def collect(self, limit=100):
        output = []

        for _ in range(limit):
            status = await self.read32(STAT)

            assert not (status & 4), "Debug bus fault"

            if await self.read32(TX_S):
                output.append(await self.read32(TX_D))

            elif status & 2:
                return output

        raise AssertionError("CPU execution timeout")


@cocotb.test()
async def test_udm_connection(dut):
    uart = UART(dut)

    await uart.reset()
    await uart.check()

    assert await uart.read32(CTRL) == 0
    assert await uart.read32(STAT) == 8


@cocotb.test()
async def test_ram_via_uart(dut):
    uart = UART(dut)

    await uart.reset()
    await uart.check()

    values = [
        0xDEADBEEF,
        0x12345678,
        0x555A0102,
        0x00000000,
        0xFFFFFFFF,
    ]

    await uart.write_words(0x100, values)

    result = await uart.read_words(0x100, len(values))

    assert result == values


@cocotb.test()
async def test_execute_program(dut):
    uart = UART(dut)

    await uart.reset()
    await uart.check()

    await uart.load("20 22 + halt")

    await uart.write32(CTRL, 1)

    assert await uart.collect() == []

    assert await uart.read32(TOS) == 42
    assert int(dut.halted.value) == 1


@cocotb.test()
async def test_output(dut):
    uart = UART(dut)

    await uart.reset()
    await uart.check()

    await uart.load("65 emit 66 emit 67 emit halt")

    await uart.write32(CTRL, 1)

    output = await uart.collect()

    assert bytes(output) == b"ABC"


@cocotb.test()
async def test_input_output(dut):
    uart = UART(dut)

    await uart.reset()
    await uart.check()

    await uart.load("key emit halt")

    await uart.write32(CTRL, 1)

    assert await uart.read32(RX_S) == 1

    await uart.write32(RX_D, 65)

    output = await uart.collect()

    assert output == [65]
