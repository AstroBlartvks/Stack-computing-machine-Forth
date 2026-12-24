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
        "machine freeze bank "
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