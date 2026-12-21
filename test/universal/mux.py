import random

import cocotb
from cocotb.triggers import Timer
from itertools import product

@cocotb.test()
async def test_mux_4_1b(dut):

    for a, b, c, d in product([0, 1], repeat=4):
        dut.A.value = a
        dut.B.value = b
        dut.C.value = c
        dut.D.value = d

        values = [a, b, c, d]

        for sel in range(4):
            dut.SEL.value = sel

            await Timer(1, unit="ns")

            actual = int(dut.Y.value)
            expected = values[sel]

            assert actual == expected, (
                f"MUX4 ошибка: SEL={sel}, "
                f"ожидал {expected}, получил {actual}"
            )

    dut._log.info("Все 64 комбинации MUX4 проверены")
    
@cocotb.test()
async def test_mux_2_32b(dut):

    rng = random.Random(42)

    for _ in range(1000):
        a = rng.randint(0, 0xFFFFFFFF)
        b = rng.randint(0, 0xFFFFFFFF)

        dut.A.value = a
        dut.B.value = b

        values = [a, b]

        for sel in range(2):
            dut.SEL.value = sel

            await Timer(1, unit="ns")

            actual = int(dut.Y.value)
            expected = values[sel]

            assert actual == expected, (
                f"MUX2 ошибка: SEL={sel}, "
                f"ожидал {expected:#010x}, "
                f"получил {actual:#010x}"
            )

    dut._log.info("Все 2000 комбинаций MUX2 проверены")