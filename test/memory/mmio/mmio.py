import random

import cocotb
from cocotb.triggers import Timer


IN_PORT = 0x00
IN_STATUS = 0x01
OUT_PORT = 0x02
OUT_STATUS = 0x03


async def tick(dut):
    dut.clk.value = 0
    await Timer(5, unit="ns")

    dut.clk.value = 1
    await Timer(5, unit="ns")


async def reset(dut):
    dut.addr.value = 0
    dut.data_in.value = 0

    dut.mem_read.value = 0
    dut.mem_write.value = 0

    dut.rx_data.value = 0
    dut.rx_valid.value = 0
    dut.tx_ready.value = 0

    dut.rst.value = 1
    await tick(dut)
    dut.rst.value = 0


async def read(dut, addr):
    dut.addr.value = addr
    dut.mem_read.value = 1
    dut.mem_write.value = 0

    await tick(dut)

    result = int(dut.data_out.value)
    dut.mem_read.value = 0

    return result


async def write(dut, addr, data):
    dut.addr.value = addr
    dut.data_in.value = data

    dut.mem_read.value = 0
    dut.mem_write.value = 1

    await tick(dut)

    dut.mem_write.value = 0


@cocotb.test()
async def test_reset(dut):
    await reset(dut)

    assert int(dut.data_out.value) == 0
    assert int(dut.tx_data.value) == 0
    assert int(dut.tx_valid.value) == 0
    assert int(dut.rx_pop.value) == 0


@cocotb.test()
async def test_input(dut):
    await reset(dut)

    rng = random.Random(42)

    assert await read(dut, IN_STATUS) == 0
    assert await read(dut, IN_PORT) == 0

    for _ in range(256):
        data = rng.randint(0, 0xFFFFFFFF)

        dut.rx_data.value = data
        dut.rx_valid.value = 1

        assert await read(dut, IN_STATUS) == 1

        dut.addr.value = IN_PORT
        dut.mem_read.value = 1
        dut.mem_write.value = 0

        await Timer(1, unit="ns")
        assert int(dut.rx_pop.value) == 1

        await tick(dut)

        actual = int(dut.data_out.value)

        assert actual == data, (
            f"MMIO IN ошибка: ожидал {data:#010x}, "
            f"получил {actual:#010x}"
        )

        dut.mem_read.value = 0
        dut.rx_valid.value = 0

        assert await read(dut, IN_STATUS) == 0

    dut._log.info("256 входных значений проверено")


@cocotb.test()
async def test_output(dut):
    await reset(dut)

    rng = random.Random(42)

    for _ in range(256):
        data = rng.randint(0, 0xFFFFFFFF)

        assert await read(dut, OUT_STATUS) == 1

        await write(dut, OUT_PORT, data)

        actual = int(dut.tx_data.value)

        assert actual == data, (
            f"MMIO OUT ошибка: ожидал {data:#010x}, "
            f"получил {actual:#010x}"
        )

        assert int(dut.tx_valid.value) == 1

        assert await read(dut, OUT_STATUS) == 0

        dut.tx_ready.value = 1
        await tick(dut)
        dut.tx_ready.value = 0

        assert int(dut.tx_valid.value) == 0

    dut._log.info("256 выходных значений проверено")


@cocotb.test()
async def test_output_busy(dut):
    await reset(dut)

    await write(dut, OUT_PORT, 1337)
    await write(dut, OUT_PORT, 9999)
    assert int(dut.tx_data.value) == 1337
    assert int(dut.tx_valid.value) == 1

    dut.tx_ready.value = 1
    await tick(dut)
    dut.tx_ready.value = 0

    await write(dut, OUT_PORT, 9999)

    assert int(dut.tx_data.value) == 9999
    assert int(dut.tx_valid.value) == 1


@cocotb.test()
async def test_reserved_addresses(dut):
    await reset(dut)

    for addr in range(0x04, 0x20):
        await write(dut, addr, 0xFFFFFFFF)

        assert await read(dut, addr) == 0
        assert int(dut.tx_valid.value) == 0
        assert int(dut.tx_data.value) == 0


@cocotb.test()
async def test_read_write_conflict(dut):
    await reset(dut)

    dut.addr.value = OUT_PORT
    dut.data_in.value = 1337

    dut.mem_read.value = 1
    dut.mem_write.value = 1

    await tick(dut)

    assert int(dut.tx_data.value) == 0
    assert int(dut.tx_valid.value) == 0
    