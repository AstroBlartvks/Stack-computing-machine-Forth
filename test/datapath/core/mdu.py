import cocotb
from cocotb.triggers import Timer


MASK = 0xFFFFFFFF

MUL = 0xD
DIV = 0xE
MOD = 0xF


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
    dut.alu_op.value = 0

    await tick(dut)

    dut.rst.value = 0


async def check(dut, op, a, b, expected):
    dut.alu_op.value = op
    dut.a.value = a & MASK
    dut.b.value = b & MASK
    dut.start.value = 1

    await tick(dut)

    dut.start.value = 0

    for _ in range(40):
        if int(dut.done.value):
            break

        assert int(dut.busy.value) == 1

        await tick(dut)
    else:
        raise AssertionError("MDU timeout")

    actual = int(dut.result.value)

    assert actual == (expected & MASK), (
        f"op={op:#x}, a={a}, b={b}: "
        f"получено {actual:#010x}, "
        f"ожидалось {expected & MASK:#010x}"
    )

    assert int(dut.busy.value) == 0

    await tick(dut)

    assert int(dut.done.value) == 0


@cocotb.test()
async def test_mdu_mul(dut):
    await reset(dut)

    await check(dut, MUL, 6, 7, 42)
    await check(dut, MUL, -6, 7, -42)
    await check(dut, MUL, 0, 123, 0)


@cocotb.test()
async def test_mdu_div(dut):
    await reset(dut)

    await check(dut, DIV, 100, 10, 10)
    await check(dut, DIV, 13, 3, 4)
    await check(dut, DIV, -13, 3, -4)
    await check(dut, DIV, 42, 0, -1)


@cocotb.test()
async def test_mdu_mod(dut):
    await reset(dut)

    await check(dut, MOD, 13, 3, 1)
    await check(dut, MOD, -13, 3, -1)
    await check(dut, MOD, 100, 10, 0)
    await check(dut, MOD, 42, 0, 42)


@cocotb.test()
async def test_mdu_sequence(dut):
    await reset(dut)

    await check(dut, MUL, 6, 7, 42)
    await check(dut, DIV, 42, 2, 21)
    await check(dut, MOD, 21, 4, 1)
    await check(dut, MUL, 10, 10, 100)
    await check(dut, MOD, 100, 3, 1)


@cocotb.test()
async def test_mdu_busy(dut):
    await reset(dut)

    dut.alu_op.value = MUL
    dut.a.value = 6
    dut.b.value = 7
    dut.start.value = 1

    await tick(dut)

    dut.start.value = 0

    assert int(dut.busy.value) == 1

    # Пытаемся запустить DIV во время MUL
    dut.alu_op.value = DIV
    dut.a.value = 100
    dut.b.value = 2
    dut.start.value = 1

    await tick(dut)

    dut.start.value = 0

    # Должен остаться результат MUL
    assert int(dut.done.value) == 1
    assert int(dut.busy.value) == 0
    assert int(dut.result.value) == 42


@cocotb.test()
async def test_mdu_invalid_op(dut):
    await reset(dut)

    for op in range(0xD):
        dut.alu_op.value = op
        dut.start.value = 1

        await tick(dut)

        assert int(dut.busy.value) == 0
        assert int(dut.done.value) == 0

    dut.start.value = 0
