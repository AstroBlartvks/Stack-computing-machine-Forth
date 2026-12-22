import cocotb
from cocotb.triggers import Timer


BIT_CYCLES = 64


async def tick(dut):
    dut.clk_i.value = 0
    await Timer(5, unit="ns")

    dut.clk_i.value = 1
    await Timer(5, unit="ns")

    return int(dut.tx_done_tick_o.value)


async def ticks(dut, count):
    done = 0

    for _ in range(count):
        done += await tick(dut)

    return done


async def reset(dut):
    dut.clk_i.value = 0
    dut.rst_i.value = 1
    dut.tx_start_i.value = 0
    dut.din_bi.value = 0
    dut.locked_i.value = 1
    dut.bitperiod_i.value = BIT_CYCLES - 1

    await tick(dut)

    dut.rst_i.value = 0

    await tick(dut)


async def send_and_check(dut, value):
    assert int(dut.tx_o.value) == 1

    dut.din_bi.value = value
    dut.tx_start_i.value = 1

    done = await tick(dut)

    dut.tx_start_i.value = 0

    assert int(dut.tx_o.value) == 0

    done += await ticks(dut, BIT_CYCLES // 2)

    assert int(dut.tx_o.value) == 0

    received = 0

    for i in range(8):
        done += await ticks(dut, BIT_CYCLES)

        bit = int(dut.tx_o.value)

        received |= bit << i

    assert received == value

    done += await ticks(dut, BIT_CYCLES)

    assert int(dut.tx_o.value) == 1

    done += await ticks(dut, BIT_CYCLES)

    assert int(dut.tx_o.value) == 1

    done += await ticks(dut, BIT_CYCLES)

    assert done == 1


@cocotb.test()
async def test_idle(dut):
    await reset(dut)

    for _ in range(100):
        assert int(dut.tx_o.value) == 1
        assert await tick(dut) == 0


@cocotb.test()
async def test_transmit_bytes(dut):
    await reset(dut)

    for value in [
        0x00,
        0xFF,
        0x55,
        0xAA,
        0x5A,
        0x01,
        0x80,
        0x41,
    ]:
        await send_and_check(dut, value)


@cocotb.test()
async def test_transmit_without_lock(dut):
    await reset(dut)

    dut.locked_i.value = 0
    dut.din_bi.value = 0x55
    dut.tx_start_i.value = 1

    await tick(dut)

    dut.tx_start_i.value = 0

    for _ in range(100):
        assert int(dut.tx_o.value) == 1
        assert await tick(dut) == 0
