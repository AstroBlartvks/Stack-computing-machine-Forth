import cocotb
from cocotb.triggers import Timer


@cocotb.test()
async def test_add(dut):
    for a, b in [
        (0, 0),
        (3, 4),
        (10, 20),
        (100, 50),
        (255, 255)
    ]:
        dut.a.value = a
        dut.b.value = b

        await Timer(1, unit="us")

        result = int(dut.sum.value)

        print(f"{a} + {b} = {result}")

        assert result == a + b