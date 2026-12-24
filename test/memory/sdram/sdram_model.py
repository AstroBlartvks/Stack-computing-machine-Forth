import cocotb
from cocotb.triggers import Timer


async def tick(d):
    d.clk.value = 0
    await Timer(5, unit='ns')
    d.clk.value = 1
    await Timer(5, unit='ns')


@cocotb.test()
async def delayed_transactions(d):
    d.rst.value = 1
    d.req.value = d.we.value = d.addr.value = d.wdata.value = 0
    await tick(d)
    d.rst.value = 0

    async def transfer(addr, data=None):
        d.req.value = 1
        d.addr.value = addr
        d.we.value = int(data is not None)
        d.wdata.value = data or 0
        for i in range(5):
            await tick(d)
            assert int(d.done.value) == int(i == 4)
        await tick(d)
        assert not d.done.value
        d.req.value = 0
        return int(d.rdata.value)

    await transfer(0, 123)
    await transfer(0x1fffff, 456)
    assert await transfer(0) == 123
    assert await transfer(0x1fffff) == 456
    d.req.value = d.we.value = 1
    d.wdata.value = 789
    await tick(d)
    d.rst.value = 1
    await tick(d)
    d.rst.value = 0
    assert await transfer(0x1fffff) == 456
