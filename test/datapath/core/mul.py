import random

import cocotb
from cocotb.triggers import Timer


MASK = 0xFFFFFFFF


async def tick(dut):
    dut.clk.value = 0
    await Timer(5, unit="ns")
    dut.clk.value = 1
    await Timer(5, unit="ns")


async def reset(dut):
    dut.rst.value = 1
    dut.start.value = 0
    dut.a.value = 0
    dut.b.value = 0

    await tick(dut)

    dut.rst.value = 0


async def check(dut, a, b):
    dut.a.value = a & MASK
    dut.b.value = b & MASK
    dut.start.value = 1

    await tick(dut)

    dut.start.value = 0

    assert int(dut.busy.value) == 1
    assert int(dut.done.value) == 0

    # Меняем входы после запуска
    dut.a.value = 123
    dut.b.value = 456

    await tick(dut)

    expected = (a * b) & MASK
    actual = int(dut.result.value)

    assert int(dut.busy.value) == 0
    assert int(dut.done.value) == 1

    assert actual == expected, (
        f"{a} * {b}: получено {actual:#010x}, "
        f"ожидалось {expected:#010x}"
    )

    await tick(dut)

    assert int(dut.done.value) == 0
    assert int(dut.result.value) == expected


@cocotb.test()
async def test_mul_basic(dut):
    await reset(dut)

    await check(dut, 0, 0)
    await check(dut, 0, 123)
    await check(dut, 123, 0)
    await check(dut, 1, 123)
    await check(dut, 6, 7)
    await check(dut, 13, 5)
    await check(dut, 100, 100)


@cocotb.test()
async def test_mul_signed(dut):
    await reset(dut)

    await check(dut, -5, 3)
    await check(dut, 5, -3)
    await check(dut, -5, -3)
    await check(dut, -1, -1)


@cocotb.test()
async def test_mul_overflow(dut):
    await reset(dut)

    await check(dut, MASK, MASK)
    await check(dut, 0x80000000, 2)
    await check(dut, 0x7FFFFFFF, 2)
    await check(dut, 1, 0x80000000)


@cocotb.test()
async def test_mul_random(dut):
    await reset(dut)

    rng = random.Random(42)

    for _ in range(100):
        a = rng.getrandbits(32)
        b = rng.getrandbits(32)

        await check(dut, a, b)


@cocotb.test()
async def test_mul_reset(dut):
    await reset(dut)

    dut.a.value = 123
    dut.b.value = 456
    dut.start.value = 1

    await tick(dut)

    dut.start.value = 0

    assert int(dut.busy.value) == 1

    # Сброс во время вычисления
    await reset(dut)

    assert int(dut.busy.value) == 0
    assert int(dut.done.value) == 0
    assert int(dut.result.value) == 0

    await check(dut, 6, 7)
