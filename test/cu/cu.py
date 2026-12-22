import cocotb
from cocotb.triggers import Timer


async def tick(dut):
    dut.clk.value = 0
    await Timer(5, unit="ns")
    dut.clk.value = 1
    await Timer(5, unit="ns")


async def reset(dut):
    dut.rst.value = 1
    dut.stall.value = 0
    dut.page_fault.value = 0
    dut.fault_cause.value = 0
    dut.opcode.value = 0

    await tick(dut)

    dut.rst.value = 0
    await Timer(1, unit="ns")


async def fetch(dut, opcode):
    dut.opcode.value = opcode

    for _ in range(4):
        await tick(dut)


@cocotb.test()
async def test_fetch_and_nop(dut):
    await reset(dut)

    # FETCH0
    assert int(dut.mpc.value) == 0
    assert int(dut.latchMAR.value) == 1
    assert int(dut.MarSel.value) == 1

    await tick(dut)

    # FETCH1
    assert int(dut.mpc.value) == 1
    assert int(dut.mem_request_rd_wr.value) == 1

    await tick(dut)

    # FETCH2
    assert int(dut.mpc.value) == 2
    assert int(dut.latchIR.value) == 1
    assert int(dut.latchMDR.value) == 0

    await tick(dut)

    # FETCH3
    assert int(dut.mpc.value) == 3

    await tick(dut)

    # NOP
    assert int(dut.mpc.value) == 5
    assert int(dut.latchPC.value) == 1
    assert int(dut.PcSel.value) == 0

    await tick(dut)

    assert int(dut.mpc.value) == 0


@cocotb.test()
async def test_halt(dut):
    await reset(dut)
    await fetch(dut, 0x01)

    assert int(dut.mpc.value) == 6
    assert int(dut.Halt.value) == 1

    for _ in range(10):
        await tick(dut)

        assert int(dut.mpc.value) == 6
        assert int(dut.Halt.value) == 1
        assert int(dut.latchPC.value) == 0
        assert int(dut.mem_request_rd_wr.value) == 0

    # из хальта через reset
    await reset(dut)

    assert int(dut.mpc.value) == 0
    assert int(dut.Halt.value) == 0


@cocotb.test()
async def test_lit(dut):
    await reset(dut)
    await fetch(dut, 0x10)

    # MAR = PC + 1
    assert int(dut.mpc.value) == 7
    assert int(dut.latchPC.value) == 0
    assert int(dut.latchMAR.value) == 1
    assert int(dut.MarSel.value) == 2

    await tick(dut)

    # MEM READ
    assert int(dut.mpc.value) == 8
    assert int(dut.mem_request_rd_wr.value) == 1

    await tick(dut)

    # MDR = MEM
    assert int(dut.mpc.value) == 9
    assert int(dut.latchMDR.value) == 1

    await tick(dut)

    # PUSH + PC = PC + 2
    assert int(dut.mpc.value) == 10
    assert int(dut.PcSel.value) == 5
    assert int(dut.DStackPush.value) == 1
    assert int(dut.latchNOS.value) == 1
    assert int(dut.NosSel.value) == 0
    assert int(dut.latchTOS.value) == 1
    assert int(dut.TosSel.value) == 1
    assert int(dut.latchPC.value) == 1

    await tick(dut)

    assert int(dut.mpc.value) == 0


@cocotb.test()
async def test_add(dut):
    await reset(dut)
    await fetch(dut, 0x20)

    # ADD-1
    assert int(dut.mpc.value) == 18
    assert int(dut.DStackPop.value) == 1
    assert int(dut.latchTOS.value) == 1
    assert int(dut.TosSel.value) == 0
    assert int(dut.alu_op.value) == 0

    await tick(dut)

    # ADD-2
    assert int(dut.mpc.value) == 19
    assert int(dut.DStackPop.value) == 0
    assert int(dut.latchNOS.value) == 1
    assert int(dut.NosSel.value) == 2
    assert int(dut.latchPC.value) == 1

    await tick(dut)

    assert int(dut.mpc.value) == 0


@cocotb.test()
async def test_stall(dut):
    await reset(dut)
    await fetch(dut, 0x11)

    # DUP
    assert int(dut.mpc.value) == 12
    assert int(dut.DStackPush.value) == 1

    dut.stall.value = 1

    for _ in range(10):
        await tick(dut)

        assert int(dut.mpc.value) == 12
        assert int(dut.DStackPush.value) == 0
        assert int(dut.latchNOS.value) == 0
        assert int(dut.latchPC.value) == 0

    dut.stall.value = 0
    await Timer(1, unit="ns")

    assert int(dut.DStackPush.value) == 1

    await tick(dut)

    assert int(dut.mpc.value) == 0

