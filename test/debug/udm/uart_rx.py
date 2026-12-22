import cocotb
from cocotb.triggers import Timer


BIT_CYCLES = 64


async def tick(dut, received):
    dut.clk_i.value = 0
    await Timer(5, unit="ns")

    dut.clk_i.value = 1
    await Timer(5, unit="ns")

    if int(dut.rx_done_tick_o.value):
        received.append(int(dut.dout_bo.value))


async def send_bit(dut, bit, received):
    dut.rx_i.value = bit

    for _ in range(BIT_CYCLES):
        await tick(dut, received)


async def send_byte(dut, value, received):
    await send_bit(dut, 0, received)

    for i in range(8):
        await send_bit(dut, (value >> i) & 1, received)

    await send_bit(dut, 1, received)


async def reset(dut):
    dut.clk_i.value = 0
    dut.rst_i.value = 1
    dut.rx_i.value = 1

    await tick(dut, [])

    dut.rst_i.value = 0

    await tick(dut, [])


@cocotb.test()
async def test_autobaud(dut):
    await reset(dut)

    received = []

    assert int(dut.locked_o.value) == 0

    await send_byte(dut, 0x55, received)

    assert int(dut.locked_o.value) == 1

    period = int(dut.bitperiod_o.value)

    assert abs(period - BIT_CYCLES) <= 1

    assert received == [0x55]


@cocotb.test()
async def test_receive_bytes(dut):
    await reset(dut)

    received = []

    values = [
        0x00,
        0xFF,
        0xAA,
        0x55,
        0x5A,
        0x01,
        0x80,
        0x41,
        0x42,
        0x43,
    ]

    await send_byte(dut, 0x55, received)

    for value in values:
        await send_byte(dut, value, received)

    assert received == [0x55] + values
