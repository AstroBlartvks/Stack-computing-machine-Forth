import cocotb
from cocotb.triggers import Timer


async def tick(d):
    d.clk.value = 0
    await Timer(5, unit='ns')
    d.clk.value = 1
    await Timer(5, unit='ns')


async def reset(d):
    for name in ('req','inv','page_type','op','in_rdata','MAR'):
        getattr(d, name).value = 0
    d.MDR.value = 1337
    d.PTBR.value = 8
    d.rst.value = d.en.value = d.user.value = d.ready.value = 1
    await tick(d)
    d.rst.value = 0


async def run(d, mem, va, op, cause=0, delay=0):
    d.MAR.value = va
    d.op.value = op
    d.req.value = 1
    trace = []
    waiting = None
    for _ in range(80):
        d.ready.value = int(delay == 0)
        await Timer(1, unit='ns')
        rd, wr, addr = [int(getattr(d, k).value) for k in ('rd','wr','PA')]
        assert not (rd and wr)
        if waiting:
            assert waiting == (rd, wr, addr)
        accepted = (rd or wr) and delay == 0
        if (rd or wr) and delay:
            waiting = rd, wr, addr
            delay -= 1
        else:
            waiting = None
        fault = int(d.fault.value)
        assert not (fault and (rd or wr))
        assert int(d.cause.value) == (cause if fault else 0)
        done = not int(d.stall.value)
        if done:
            assert fault == bool(cause) and (fault or accepted)
        await tick(d)
        if accepted:
            trace.append((addr, wr))
            if wr:
                mem[addr] = int(d.wdata.value)
            else:
                d.in_rdata.value = mem.get(addr, 0)
        if done:
            d.req.value = 0
            return trace
    raise AssertionError('timeout')


@cocotb.test()
async def hit_permissions_and_invalidation(d):
    await reset(d)
    mem = {513: 256 | 0x27}
    assert await run(d, mem, 69, 1, delay=3) == [(513,0),(261,0)]
    assert await run(d, mem, 69, 1) == [(261,0)]
    assert await run(d, mem, 69, 2, 15) == []
    assert await run(d, mem, 69, 0, 12) == []
    mem[513] = 320 | 0x2f
    d.inv.value = 1
    await tick(d)
    d.inv.value = 0
    assert await run(d, mem, 69, 2) == [(513,0),(325,1)]
    assert mem[325] == 1337
    assert await run(d, mem, 69, 2, delay=4) == [(325,1)]


@cocotb.test()
async def invalid_ranges_and_mmio(d):
    await reset(d)
    for pte in (0, 1, 7, 0x201027):
        assert await run(d, {512:pte}, 0, 1, 13) == [(512,0)]
    assert await run(d, {}, 4096, 1, 13) == []
    d.page_type.value = 1
    assert await run(d, {}, 1<<30, 0, 12) == []
    assert await run(d, {512:0x33}, 0, 0, 12) == [(512,0)]
    assert await run(d, {512:0xffff0001}, 0, 0, 12) == [(512,0)]
    d.PTBR.value = 0x201000 >> 6
    assert await run(d, {}, 0, 1, 13) == []
    d.user.value = 0
    assert await run(d, {}, 0xffff0000, 1) == [(0xffff0000,0)]
    d.user.value = 1
    d.en.value = 0
    assert await run(d, {}, 12, 2) == [(12,1)]


@cocotb.test()
async def physical_boundaries(d):
    await reset(d)
    d.user.value = 0
    assert await run(d, {}, 0xfff, 0) == [(0xfff, 0)]
    assert await run(d, {}, 0x201000, 1, 13) == []
    assert await run(d, {}, 0xfffeffff, 2, 15) == []
    assert await run(d, {}, 0xffff0000, 0, 12) == []
    assert await run(d, {}, 0xffffffff, 2) == [(0xffffffff, 1)]


@cocotb.test()
async def last_table_and_high_io(d):
    await reset(d)
    d.PTBR.value = 63
    mem = {0xfc0: 0xffff003f}
    assert await run(d, mem, 2, 1) == [(0xfc0, 0), (0xffff0002, 0)]
    assert await run(d, mem, 2, 0, 12) == []
    d.PTBR.value = 0xffff0000 >> 6
    assert await run(d, {}, 64, 1, 13) == []
