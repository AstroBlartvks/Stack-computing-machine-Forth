import cocotb
from cocotb.triggers import Timer


async def tick(dut, **signals):
    for name, value in signals.items():
        getattr(dut, name).value = value

    dut.clk.value = 0
    await Timer(5, unit="ns")

    dut.clk.value = 1
    await Timer(5, unit="ns")


async def reset(dut, names):
    for name in names.split():
        getattr(dut, name).value = 0

    await tick(dut, rst=1)
    dut.rst.value = 0

@cocotb.test()
async def test_timer(dut):

    await reset(dut, "rd wr addr wdata")
    assert int(dut.irq.value) == 0
    await tick(
        dut,
        rd=1,
        addr=4
    )

    assert int(dut.rdata.value) == 0

    await tick(
        dut,
        rd=0,
        wr=1,
        addr=7,
        wdata=0
    )

    await tick(
        dut,
        addr=6,
        wdata=5
    )

    await tick(
        dut,
        wr=0,
        rd=1,
        addr=6
    )

    assert int(dut.rdata.value) == 5
    assert int(dut.irq.value) == 0

    await tick(dut, rd=0)

    assert int(dut.irq.value) == 1

    await tick(
        dut,
        wr=1,
        addr=7,
        wdata=1
    )

    assert int(dut.irq.value) == 1

    await tick(
        dut,
        addr=6,
        wdata=0
    )

    assert int(dut.irq.value) == 0

    await tick(
        dut,
        wr=0,
        rd=1,
        addr=7
    )

    assert int(dut.rdata.value) == 1

