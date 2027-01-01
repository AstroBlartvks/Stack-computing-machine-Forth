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

async def write(dut, addr, value):
    await tick(
        dut,
        wr=1,
        rd=0,
        addr=addr,
        wdata=value
    )


async def read(dut, addr):
    await tick(
        dut,
        wr=0,
        rd=1,
        addr=addr
    )

    return int(dut.rdata.value)

@cocotb.test()
async def test_context(dut):

    await reset(
        dut,
        "stack_op imm machine freeze bank "
        "dpush dpop rpush rpop "
        "we_tos we_nos we_tors "
        "tos_next nos_next tors_next "
        "capture resume_pc ptbr "
        "status cause tval scratch "
        "rd wr addr wdata"
    )

    await tick(
        dut,
        bank=1,

        we_tos=1,
        we_nos=1,
        we_tors=1,

        tos_next=11,
        nos_next=22,
        tors_next=33
    )

    await tick(
        dut,
        we_tos=0,
        we_nos=0,
        we_tors=0,

        dpush=1,
        rpush=1
    )

    await tick(
        dut,
        dpush=0,
        rpush=0,

        capture=1,

        resume_pc=100,
        ptbr=513,
        status=8,
        cause=7,
        tval=42,
        scratch=99
    )

    await tick(
        dut,
        capture=0,
        machine=1,
        bank=0
    )

    await write(dut, 8, 1 << 10)

    header = [
        await read(dut, 9)
        for _ in range(11)
    ]

    assert header == [
        11,     # TOS
        22,     # NOS
        33,     # TORS
        1,      # DSP
        1,      # RSP
        100,    # PC
        513,    # PTBR
        8,      # MSTATUS
        7,      # MCAUSE
        42,     # MTVAL
        99      # MSCRATCH
    ]

    for offset, expected in [
        (0, header),
        (16, [22]),
        (272, [33])
    ]:

        await write(
            dut,
            8,
            (1 << 10) + offset
        )

        data = [
            await read(dut, 9)
            for _ in expected
        ]

        assert data == expected

        await write(
            dut,
            8,
            (2 << 10) + offset
        )

        for word in data:
            await write(dut, 9, word)

    assert await read(dut, 10) == 0

    await write(dut, 8, 2 << 10)

    restored = [
        await read(dut, 9)
        for _ in range(11)
    ]

    assert restored == header

    await write(dut, 8, 0)
    await write(dut, 9, 123)

    assert await read(dut, 10) == 1

    assert int(dut.tos.value) == 0

    await write(dut, 10, 1)

    await write(
        dut,
        8,
        (2 << 10) + 3
    )

    await write(dut, 9, 257)

    assert await read(dut, 10) == 1

    await write(dut, 10, 1)

    await write(dut, 8, 1 << 10)

    dut.machine.value = 0

    assert await read(dut, 9) == 0

    for bank in (2, 1):

        await tick(
            dut,
            rd=0,
            bank=bank,
            dpop=1,
            rpop=1
        )

        assert int(dut.to_nos.value) == 22
        assert int(dut.to_tors.value) == 33

        assert int(dut.dsp.value) == 0
        assert int(dut.rsp.value) == 0

@cocotb.test()
async def test_forth2_banks(dut):
    import random

    await reset(dut, "machine freeze bank dpush dpop rpush rpop we_tos we_nos we_tors "
                     "tos_next nos_next tors_next capture resume_pc ptbr status cause tval "
                     "scratch rd wr addr wdata stack_op imm")
    rng = random.Random(4321)
    stacks = [[] for _ in range(4)]

    async def step(bank, op=0, n=0, value=None, pop=False):
        items = stacks[bank]
        await tick(dut, bank=bank, stack_op=op, imm=n & 0xffffff,
                   dpush=int(value is not None), dpop=int(pop),
                   we_tos=int(value is not None), we_nos=int(value is not None),
                   tos_next=value or 0, nos_next=items[-1] if items else 0)
        if value is not None and len(items) < int(dut.data_stack.lsp.value):
            items.append(value)
        if pop and items:
            items.pop()

    def check(bank):
        items = stacks[bank]
        assert int(dut.dsp.value) == len(items)
        if items:
            assert int(dut.tos.value) == items[-1]
        if len(items) > 1:
            assert int(dut.nos.value) == items[-2]

    for bank in range(4):
        for i in range(256):
            await step(bank, value=1000*bank+i)
            check(bank)
        await step(bank, value=888)
        check(bank)
        assert int(dut.error.value)
        for i in range(256):
            await step(bank,pop=True)
            check(bank)
    await tick(dut, machine=1, dpop=0, wr=1, addr=10, wdata=1)
    await tick(dut, wr=0, dpop=1)
    assert int(dut.error.value)
    await tick(dut, dpop=0, wr=1, addr=10, wdata=1)
    dut.wr.value = 0
    for bank in range(4):
        await step(bank,7,-(bank+1))
        await step(bank,value=100+bank)
        await step(bank,6,bank)
        stacks[bank].pop()
        await step(bank,value=255-bank)
        await step(bank,2)
        stacks[bank].pop()
    for bank in reversed(range(4)):
        await step(bank,5,bank)
        stacks[bank].append(100+bank)
        check(bank)
        assert int(dut.data_stack.lsp.value)==255-bank
        assert int(dut.data_stack.esp.value)==255-bank
    for _ in range(1200):
        b = rng.randrange(4)
        if not stacks[b] or rng.randrange(2):
            await step(b,value=rng.getrandbits(32))
        else:
            await step(b,pop=True)
        check(b)
    assert not int(dut.error.value)
    await step(0,value=4321)
    await step(0,7,-255)
    assert int(dut.error.value) and int(dut.data_stack.lsp.value)==255
    await tick(dut, stack_op=0, wr=1, addr=10, wdata=1)
    for off, expected in [(11,254),(12,254),(16+255,101)]:
        await write(dut,8,1024+off)
        assert await read(dut,9)==expected
