import random

import cocotb
from cocotb.triggers import Timer


@cocotb.test()
async def test_address_decoder(dut):
    rng = random.Random(42)
    addresses = [0, 0xFDF, 0xFE0, 0xFFF, 0x1000, 0x200fff, 0x201000, 0xFFFEFFFF,
                 0xFFFF0000, 0xFFFF0100, 0xFFFF0203, 0xFFFFFFFF]
    for lo, hi in [(0, 0xFFF), (0x1000, 0x200fff), (0x201000, 0xFFFEFFFF), (0xFFFF0000, 0xFFFFFFFF)]:
        addresses.extend(rng.randint(lo, hi) for _ in range(32))
    for addr in addresses:
        dut.address_from_MAR.value = addr
        await Timer(1, unit="ns")
        io = addr >= 0xFFFF0000
        assert int(dut.select_mem_type.value) == io, hex(addr)
        assert int(dut.select_sdram.value) == (0x1000 <= addr < 0x201000)
        assert int(dut.address_valid.value) == (io or addr < 0x201000), hex(addr)
