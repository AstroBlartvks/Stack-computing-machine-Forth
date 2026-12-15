import random

import cocotb
from cocotb.triggers import Timer


async def tick(dut):
    dut.clk.value = 0
    await Timer(5, unit="ns")

    dut.clk.value = 1
    await Timer(5, unit="ns")


@cocotb.test()
async def test_ram(dut):
    random.seed(42)
    test_vals = []

    dut.mem_write.value = 1
    for x in range(4096):
        addr = x
        data = random.randint(0, 0xFFFFFFFF)
        test_vals.append((addr, data))

        dut.addr.value = addr
        dut.data_in.value = data
        await tick(dut)

    dut.mem_write.value = 0
    random.shuffle(test_vals)
    dut.mem_read.value = 1

    for (a, d) in test_vals:
        dut.addr.value = a
        await tick(dut)

        actual = int(dut.data_out.value)
        expected = d

        assert actual == expected, (
            f"RAM ошибка: addr={a:#04x}, "
            f"ожидал {expected:#010x}, "
            f"получил {actual:#010x}"
        ) 
    dut.mem_read.value = 0
