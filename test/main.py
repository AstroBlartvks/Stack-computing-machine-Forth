import cocotb
from cocotb.triggers import Timer


async def tick(dut):
    dut.clk.value = 0
    await Timer(5, unit="ns")
    dut.clk.value = 1
    await Timer(5, unit="ns")


@cocotb.test()
async def test_main(dut):
    dut.rst.value = 1
    dut.rx_data.value = 0
    dut.rx_valid.value = 0
    dut.tx_ready.value = 0

    await tick(dut)

    program = [
        0x10000000,  # LIT
        20,
        0x10000000,  # LIT
        22,
        0x20000000,  # ADD
        0x10000000,  # LIT OUT_PORT
        0x00000FE2,  
        0x31000000,  # STORE
        0x01000000,  # HALT
    ]

    for addr, word in enumerate(program):
        dut.u_ram.memory[addr].value = word

    dut.rst.value = 0

    for cycle in range(1000):
        await tick(dut)

        if int(dut.Halt.value) == 1:
            break
    else:
        assert False, "Процессор не остановился"

    assert int(dut.tx_valid.value) == 1, "Нет вывода MMIO"
    assert int(dut.tx_data.value) == 42, "Неверный результат"

    dut._log.info(f"Результат: {int(dut.tx_data.value)}")
    dut._log.info(f"Процессор остановился через {cycle + 1} тактов")
