import struct

import cocotb
from cocotb.triggers import Timer

from compiler.translator import translate
from compiler.isa import to_bytes


CTRL, STAT     = 0x10000, 0x10004
PC,   TOS      = 0x10008, 0x1000C
RX_D, RX_S     = 0x10018, 0x1001C
TX_D, TX_S     = 0x10020, 0x10024


async def tick(d):
    d.clk.value = 0
    await Timer(5, unit="ns")
    d.clk.value = 1
    await Timer(5, unit="ns")


async def reset(d):
    d.rst.value        = 1
    d.host_reset.value = 0
    d.req.value        = 0
    d.we.value         = 0
    d.addr.value       = 0
    d.wdata.value      = 0
    d.be.value         = 15
    await tick(d)
    d.rst.value = 0
    await tick(d)


async def access(d, addr, value=None):
    d.clk.value   = 0
    d.addr.value  = addr
    d.wdata.value = 0 if value is None else value
    d.we.value    = int(value is not None)
    d.req.value   = 1
    await Timer(5, unit="ns")
    assert int(d.ack.value) == 1

    d.clk.value = 1
    await Timer(5, unit="ns")
    d.req.value = 0

    if value is None:
        assert int(d.resp.value) == 1
        result = int(d.rdata.value)
    else:
        assert int(d.resp.value) == 0
        result = None

    await tick(d)
    assert int(d.resp.value) == 0
    return result


async def load(d, source, runtime=False):
    await access(d, CTRL, 0)
    binary = to_bytes(translate(source, include_runtime=runtime))
    for i, (word,) in enumerate(struct.iter_unpack(">I", binary)):
        await access(d, i * 4, word)
        assert await access(d, i * 4) == word


async def run_and_collect(d, input_data=()):
    await access(d, CTRL, 1)

    for value in input_data:
        assert await access(d, RX_S) == 1
        await access(d, RX_D, value)

    output = []
    for _ in range(10000):
        status = await access(d, STAT)
        assert not status & 4

        if await access(d, TX_S):
            output.append(await access(d, TX_D))
        elif status & 2:
            return output

    raise AssertionError("Timeout")


@cocotb.test()
async def test_memory_and_stop(d):
    await reset(d)
    assert await access(d, STAT) == 8

    for a, v in [(0, 0x10000000), (4, 42), (8, 0x01000000)]:
        await access(d, a, v)
        assert await access(d, a) == v

    assert await run_and_collect(d) == []
    assert await access(d, TOS) == 42
    assert await access(d, PC)  == 2

    await load(d, "7 6 * halt")
    assert await run_and_collect(d) == []
    assert await access(d, TOS) == 42


@cocotb.test()
async def test_hello_and_echo(d):
    await reset(d)
    await load(d, '." Hello, World!" cr', runtime=True)
    data = await run_and_collect(d)
    assert ''.join(map(chr, data)) == "Hello, World!\n"

    await load(d, "key emit halt")
    assert await run_and_collect(d, [65]) == [65]


@cocotb.test()
async def test_reject_live_ram(d):
    await reset(d)
    await access(d, 0, 0x40000000)  # JMP 0
    await access(d, CTRL, 1)

    assert await access(d, 0) == 0xBAD0ADD0
    await access(d, 0, 0xDEADBEEF)
    assert (await access(d, STAT)) & 4

    await access(d, CTRL, 0)
    assert await access(d, 0) == 0x40000000
    assert await access(d, STAT) == 8


@cocotb.test()
async def last_bram_word(d):
    await reset(d)
    await access(d, 0x3ffc, 0x12345678)
    assert await access(d, 0x3ffc) == 0x12345678
    assert await access(d, 0x4000) == 0xBAD0ADD0
