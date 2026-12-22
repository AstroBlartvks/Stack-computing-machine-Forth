import os
import struct
from collections import deque
from pathlib import Path

import cocotb
from cocotb.triggers import Timer


async def tick(dut):
    dut.clk.value = 0

    await Timer(5, unit="ns")

    pop = int(dut.rx_pop.value)

    tx = None

    if int(dut.tx_valid.value) and int(dut.tx_ready.value):
        tx = int(dut.tx_data.value)

    dut.clk.value = 1

    await Timer(5, unit="ns")

    return pop, tx


@cocotb.test()
async def simulate(dut):
    binary = Path(os.environ["PROGRAM_PATH"]).read_bytes()

    queue = deque(map(ord, os.environ["FORTH_INPUT"]))

    limit = int(os.environ["MAX_CYCLES"])

    dut.rst.value = 1
    dut.rx_valid.value = 0
    dut.rx_data.value = 0
    dut.tx_ready.value = 1

    await tick(dut)

    for addr, (word,) in enumerate(
        struct.iter_unpack(">I", binary)
    ):
        dut.u_ram.memory[addr].value = word

    dut.rst.value = 0

    dp = dut.u_datapath

    for cycle in range(1, limit + 1):
        dut.rx_valid.value = int(bool(queue))
        dut.rx_data.value = queue[0] if queue else 0

        pop, tx = await tick(dut)

        if pop:
            queue.popleft()

        if tx is not None:
            print(chr(tx), end="", flush=True)

        if int(dut.Halt.value) and not int(dut.tx_valid.value):
            print(
                f"\nHALT | cycles={cycle} "
                f"| PC={int(dp.PC.value)} "
                f"| TOS={int(dp.TOS.value)}"
            )

            return

    raise AssertionError(
        f"Timeout: {limit} cycles, PC={int(dp.PC.value)}"
    )
