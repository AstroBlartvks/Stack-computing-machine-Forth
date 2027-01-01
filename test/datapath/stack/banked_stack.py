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
async def test_banks(dut):

    await reset(
        dut,
        "wt wn set_t set_n set_l set_e next_t next_n op imm bank push pop din slot idx "
        "svc_rd svc_wr set_sp wdata"
    )

    for i in range(256):
        for bank in range(4):

            value = 1000 * bank + i

            await tick(
                dut,
                bank=bank,
                push=1,
                din=value
            )

            assert int(dut.depth.value) == i + 1

    await tick(
        dut,
        bank=0,
        din=99999
    )

    assert int(dut.depth.value) == 256

    await tick(
        dut,
        push=0,
        slot=2,
        idx=7,
        svc_rd=1
    )

    assert int(dut.svc_q.value) == 2007
    assert int(dut.saved_depth.value) == 256

    for i in reversed(range(256)):
        for bank in range(4):

            await tick(
                dut,
                bank=bank,
                svc_rd=0,
                pop=1
            )

            expected = 1000 * bank + i

            assert int(dut.dout.value) == expected
            assert int(dut.depth.value) == i

    await tick(dut)

    assert int(dut.depth.value) == 0
    assert int(dut.dout.value) == 0

