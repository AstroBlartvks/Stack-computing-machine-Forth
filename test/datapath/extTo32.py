import cocotb
import random
from cocotb.triggers import Timer


@cocotb.test()
async def test_ext32(dut):
    random.seed(42)

    for _ in range(1000):
        t1 = random.randint(0, 2**23 - 1)
        t2 = random.randint(2**23, 2**24 - 1)

        dut.data_in.value = t1
        await Timer(1, unit="ns")
        assert int(dut.data_out.value) == t1

        dut.data_in.value = t2
        await Timer(1, unit="ns")
        assert int(dut.data_out.value) == (t2 | 0xFF000000)

    for value, expected in (
        (0x000000, 0x00000000),
        (0x7FFFFF, 0x007FFFFF),
        (0x800000, 0xFF800000),
        (0xFFFFFF, 0xFFFFFFFF),
    ):
        dut.data_in.value = value
        await Timer(1, unit="ns")
        assert int(dut.data_out.value) == expected
