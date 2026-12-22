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


def signed(value):
    value &= MASK

    if value & 0x80000000:
        return value - 2**32

    return value


def reference(a, b):
    a = signed(a)
    b = signed(b)

    if b == 0:
        return MASK, a & MASK

    q = abs(a) // abs(b)

    if (a < 0) != (b < 0):
        q = -q

    r = a - q * b

    return q & MASK, r & MASK


async def check(dut, a, b):
    dut.a.value = a & MASK
    dut.b.value = b & MASK
    dut.start.value = 1

    await tick(dut)

    dut.start.value = 0

    if (b & MASK) != 0:
        assert int(dut.busy.value) == 1
        assert int(dut.done.value) == 0

        for cycle in range(16):
            await tick(dut)

            if cycle < 15:
                assert int(dut.busy.value) == 1
                assert int(dut.done.value) == 0

    expected_q, expected_r = reference(a, b)

    actual_q = int(dut.quotient.value)
    actual_r = int(dut.remainder.value)

    assert int(dut.busy.value) == 0
    assert int(dut.done.value) == 1

    assert actual_q == expected_q, (
        f"DIV {a}, {b}: получено {actual_q:#010x}, "
        f"ожидалось {expected_q:#010x}"
    )

    assert actual_r == expected_r, (
        f"MOD {a}, {b}: получено {actual_r:#010x}, "
        f"ожидалось {expected_r:#010x}"
    )

    await tick(dut)

    assert int(dut.done.value) == 0
    assert int(dut.quotient.value) == expected_q
    assert int(dut.remainder.value) == expected_r


@cocotb.test()
async def test_div_basic(dut):
    await reset(dut)

    await check(dut, 13, 3)
    await check(dut, 100, 10)
    await check(dut, 42, 6)
    await check(dut, 3, 10)
    await check(dut, 0, 5)
    await check(dut, 1, 1)
    await check(dut, 123, 1)


@cocotb.test()
async def test_div_signed(dut):
    await reset(dut)

    await check(dut, -13, 3)
    await check(dut, 13, -3)
    await check(dut, -13, -3)
    await check(dut, -1, 2)
    await check(dut, -100, 10)


@cocotb.test()
async def test_div_zero(dut):
    await reset(dut)

    await check(dut, 0, 0)
    await check(dut, 100, 0)
    await check(dut, -100, 0)
    await check(dut, MASK, 0)


@cocotb.test()
async def test_div_boundaries(dut):
    await reset(dut)

    await check(dut, 0x80000000, -1)
    await check(dut, 0x80000000, 1)
    await check(dut, 0x80000000, 2)
    await check(dut, 0x7FFFFFFF, 1)
    await check(dut, 0x7FFFFFFF, 0x80000000)
    await check(dut, 0x80000000, 0x80000000)


@cocotb.test()
async def test_div_random(dut):
    await reset(dut)

    rng = random.Random(42)

    for _ in range(100):
        a = rng.getrandbits(32)
        b = rng.getrandbits(32)

        await check(dut, a, b)

    for _ in range(100):
        a = rng.getrandbits(32)
        b = rng.randint(-100, 100)

        await check(dut, a, b)


@cocotb.test()
async def test_div_reset(dut):
    await reset(dut)

    dut.a.value = 1234
    dut.b.value = 7
    dut.start.value = 1

    await tick(dut)

    dut.start.value = 0

    for _ in range(10):
        await tick(dut)

    assert int(dut.busy.value) == 1

    await reset(dut)

    assert int(dut.busy.value) == 0
    assert int(dut.done.value) == 0
    assert int(dut.quotient.value) == 0
    assert int(dut.remainder.value) == 0

    await check(dut, 42, 6)
