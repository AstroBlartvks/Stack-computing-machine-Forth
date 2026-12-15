import random

import cocotb
from cocotb.triggers import Timer


async def tick(dut):
    dut.clk.value = 0
    await Timer(5, unit="ns")

    dut.clk.value = 1
    await Timer(5, unit="ns")


async def reset(dut):
    dut.FROM_TORS.value = 0
    dut.RStackPush.value = 0
    dut.RStackPop.value = 0

    dut.rst.value = 1
    await tick(dut)
    dut.rst.value = 0


@cocotb.test()
async def test_push_pop(dut):
    await reset(dut)

    rng = random.Random(42)

    values = [
        rng.randint(0, 0xFFFFFFFF)
        for _ in range(256)
    ]

    # пуш
    dut.RStackPush.value = 1
    dut.RStackPop.value = 0

    for value in values:
        dut.FROM_TORS.value = value
        await tick(dut)

    # поп
    dut.RStackPush.value = 0
    dut.RStackPop.value = 1

    for expected in reversed(values):
        await tick(dut)

        actual = int(dut.TO_TORS.value)

        assert actual == expected, (
            f"POP ошибка: ожидал {expected:#010x}, "
            f"получил {actual:#010x}"
        )

    dut.RStackPop.value = 0

    dut._log.info("Все 256 элементов верифнул RStack")