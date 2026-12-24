import cocotb
from cocotb.triggers import Timer


async def tick(d):
    d.clk.value = 0
    await Timer(5, unit='ns')
    d.clk.value = 1
    await Timer(5, unit='ns')


@cocotb.test()
async def page_walk_is_not_cpu_completion(d):
    for name in ('req','inv','page_type','op','hit','leaf'):
        getattr(d, name).value = 0
    for name in ('rst','en','user','ready','physical_ok','va_ok','valid','allow','table_ok','target_ok'):
        getattr(d, name).value = 1
    await tick(d)
    d.rst.value = 0
    d.req.value = 1
    d.op.value = 2
    d.leaf.value = 1
    await Timer(1, unit='ns')
    assert d.start.value and d.load.value and int(d.init.value) == 3
    await tick(d)
    await tick(d)
    assert d.rd.value and d.stall.value and not d.wr.value
    await tick(d)
    assert d.pte_we.value and d.stall.value and not d.rd.value
    await tick(d)
    assert d.stall.value and not d.inc.value
    await tick(d)
    assert d.fill.value and d.stall.value
    d.ready.value = 0
    await tick(d)
    assert d.wr.value and d.stall.value
    d.ready.value = 1
    await Timer(1, unit='ns')
    assert d.wr.value and not d.stall.value
    await tick(d)
    d.req.value = 0
    await Timer(1, unit='ns')
    assert not d.wr.value and not d.rd.value
