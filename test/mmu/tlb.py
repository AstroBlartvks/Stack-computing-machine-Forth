import cocotb
from cocotb.triggers import Timer


async def cycle(d, tag, data=0, we=0, reset=0):
    d.clk.value = 0
    d.VPN.value = tag
    d.PTE.value = data
    d.WE.value = we
    d.R.value = reset
    await Timer(5, unit='ns')
    d.clk.value = 1
    await Timer(5, unit='ns')


@cocotb.test()
async def replace_update_flush(d):
    await cycle(d, 0, reset=1)
    for i in range(8):
        await cycle(d, i, 100+i, 1)
    await cycle(d, 2, 200, 1)
    for i in range(8):
        await cycle(d, i)
        assert d.hit.value and int(d.Q.value) == (200 if i == 2 else 100+i)
    await cycle(d, 0x800000, 333, 1)
    await cycle(d, 0)
    assert not d.hit.value
    await cycle(d, 0x800000)
    assert d.hit.value and int(d.Q.value) == 333
    await cycle(d, 1, 123, 1, 1)
    for tag in [*range(8), 0x800000]:
        await cycle(d, tag)
        assert not d.hit.value
