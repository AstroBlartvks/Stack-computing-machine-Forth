import cocotb
from cocotb.triggers import Timer


async def tick(dut, **signals):
    controls = [
        "rst", "alu_op",
        "latchNOS", "NosSel",
        "latchTOS", "TosSel",
        "latchIR",
        "latchMAR", "MarSel",
        "latchMDR", "MdrSel",
        "latchPC", "PcSel",
        "latchTORS", "TorsSel",
        "DStackPush", "DStackPop",
        "RStackPush", "RStackPop",
        "mem_data_out"
    ]

    for name in controls:
        getattr(dut, name).value = signals.get(name, 0)

    dut.clk.value = 0
    await Timer(5, unit="ns")
    dut.clk.value = 1
    await Timer(5, unit="ns")


async def reset(dut):
    await tick(dut, rst=1)


@cocotb.test()
async def test_reset(dut):
    await reset(dut)

    for name in ["TOS", "NOS", "TORS", "MAR", "MDR", "PC", "IR"]:
        assert int(getattr(dut, name).value) == 0

    assert int(dut.zflag.value) == 1
    assert int(dut.opcode.value) == 0


@cocotb.test()
async def test_fetch_and_lit(dut):
    await reset(dut)

    # PC -> MAR
    await tick(dut, latchMAR=1, MarSel=1)
    assert int(dut.mem_addr.value) == 0

    # mem_data -> MDR
    await tick(
        dut,
        latchMDR=1,
        MdrSel=0,
        mem_data_out=0x10000539
    )

    assert int(dut.MDR.value) == 0x10000539

    # MDR -> IR
    await tick(dut, latchIR=1)

    assert int(dut.opcode.value) == 0x10
    assert int(dut.extended_operand.value) == 1337

    # операнд -> MDR
    await tick(dut, latchMDR=1, MdrSel=3)

    # MDR -> TOS
    await tick(dut, latchTOS=1, TosSel=1)

    assert int(dut.TOS.value) == 1337
    assert int(dut.zflag.value) == 0


@cocotb.test()
async def test_alu_and_swap(dut):
    await reset(dut)

    # NOS = 10
    await tick(dut, latchMDR=1, mem_data_out=10)
    await tick(dut, latchNOS=1, NosSel=1)

    # TOS = 20
    await tick(dut, latchMDR=1, mem_data_out=20)
    await tick(dut, latchTOS=1, TosSel=1)

    # SWAP
    await tick(
        dut,
        latchNOS=1, NosSel=0,
        latchTOS=1, TosSel=2
    )

    assert int(dut.NOS.value) == 20
    assert int(dut.TOS.value) == 10

    # ADD
    await tick(dut, alu_op=0, latchTOS=1, TosSel=0)

    assert int(dut.TOS.value) == 30

    # SUB
    await tick(dut, alu_op=1, latchTOS=1, TosSel=0)

    assert int(dut.TOS.value) == 0xFFFFFFF6


@cocotb.test()
async def test_datastack(dut):
    await reset(dut)

    # NOS = 1337
    await tick(dut, latchMDR=1, mem_data_out=1337)
    await tick(dut, latchNOS=1, NosSel=1)

    # PUSH
    await tick(dut, DStackPush=1)

    # NOS = 0
    await tick(dut, latchNOS=1, NosSel=3)
    assert int(dut.NOS.value) == 0

    # DPOP-1
    await tick(dut, DStackPop=1)
    assert int(dut.NOS.value) == 0

    # DPOP-2
    await tick(dut, latchNOS=1, NosSel=2)
    assert int(dut.NOS.value) == 1337


@cocotb.test()
async def test_returnstack(dut):
    await reset(dut)

    # PC = 10
    for _ in range(10):
        await tick(dut, latchPC=1, PcSel=0)

    # TORS = PC + 1
    await tick(dut, latchTORS=1, TorsSel=1)
    assert int(dut.TORS.value) == 11

    # PUSH
    await tick(dut, RStackPush=1)

    # TORS = 0
    await tick(dut, latchTORS=1, TorsSel=3)
    assert int(dut.TORS.value) == 0

    # RPOP-1-2
    await tick(dut, RStackPop=1)
    await tick(dut, latchTORS=1, TorsSel=2)

    assert int(dut.TORS.value) == 11

    # TORS -> PC
    await tick(dut, latchPC=1, PcSel=2)
    assert int(dut.PC.value) == 11


@cocotb.test()
async def test_pc(dut):
    await reset(dut)

    # PC
    for expected in range(1, 11):
        await tick(dut, latchPC=1, PcSel=0)
        assert int(dut.PC.value) == expected

    await tick(dut)
    assert int(dut.PC.value) == 10

    await tick(dut, latchPC=1, PcSel=5)
    assert int(dut.PC.value) == 0

    await tick(dut, latchPC=1, PcSel=6)
    assert int(dut.PC.value) == dut.MEPC.value

    await tick(dut, latchPC=1, PcSel=7)
    assert int(dut.PC.value) == dut.MTVEC.value


@cocotb.test()
async def test_jz(dut):
    await reset(dut)

    # JZ на адр 100
    await tick(dut, latchMDR=1, mem_data_out=0x41000064)
    await tick(dut, latchIR=1)

    # TOS = 0 переход
    await tick(dut, latchPC=1, PcSel=4)
    assert int(dut.PC.value) == 100

    # TOS = 1
    await tick(dut, latchMDR=1, mem_data_out=1)
    await tick(dut, latchTOS=1, TosSel=1)

    # TOS = 1 не переход
    await tick(dut, latchPC=1, PcSel=4)
    assert int(dut.PC.value) == 101
