import os
import sys
import struct
from collections import deque
from pathlib import Path

import cocotb
from cocotb.triggers import Timer

from compiler.isa import Opcode, encode_instruction
from loader import (
    KERNEL_BASE,
    BOOT_READY,
    BOOT_OK,
    ERRORS,
)


async def tick(dut):
    """Выполняет один такт процессора и проверяет UART."""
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
    """Загружает программу в BSRAM и запускает процессор."""
    binary = Path(os.environ["PROGRAM_PATH"]).read_bytes()

    kernel_path = os.environ.get("KERNEL_PATH", "")

    limit = int(os.environ["MAX_CYCLES"])

    user_input = deque(map(ord, os.environ["FORTH_INPUT"]))

    # Подготовка загрузки ядра.
    if kernel_path:
        packet = Path(kernel_path).read_bytes()

        queue = deque()
        state = "WAIT_READY"

        print(f"Kernel packet: {len(packet)} bytes")
    else:
        packet = b""

        queue = user_input
        state = "RUNNING"

    # Сброс процессора.
    dut.rst.value = 1
    dut.rx_valid.value = 0
    dut.rx_data.value = 0
    dut.tx_ready.value = 1

    await tick(dut)

    origin = int(os.getenv("DIRECT_ORIGIN", "0")) // 4
    if origin:
        dut.u_ram.memory[0].value = encode_instruction(Opcode.JMP, origin)
        memory = dut.u_sdram.memory
        offset = origin - KERNEL_BASE
    else:
        memory = dut.u_ram.memory
        offset = 0
    for addr, (word,) in enumerate(struct.iter_unpack(">I", binary), offset):
        memory[addr].value = word

    dut.rst.value = 0

    byte_output = range(int(os.getenv("BYTE_OUTPUT_START", 0)), int(os.getenv("BYTE_OUTPUT_END", 0)))
    dp = dut.u_datapath

    for cycle in range(1, limit + 1):

        # Передача очередного байта в процессор.
        dut.rx_valid.value = int(bool(queue))
        dut.rx_data.value = queue[0] if queue else 0

        pop, tx = await tick(dut)

        # Процессор принял байт.
        if pop and queue:
            queue.popleft()

            if state == "LOADING" and not queue:
                state = "WAIT_OK"

                print(f"Kernel sent | cycles={cycle}")

        # Процессор отправил данные.
        if tx is not None:

            if state == "WAIT_READY":
                if tx != BOOT_READY:
                    error = ERRORS.get(tx, "Неизвестный ответ")

                    raise AssertionError(
                        f"Boot error {tx}: {error}"
                    )

                print(f"BOOT_READY | cycles={cycle}")

                queue.extend(packet)
                state = "LOADING"

            elif state == "LOADING":
                error = ERRORS.get(tx, "Неожиданный ответ")

                raise AssertionError(
                    f"Boot error {tx}: {error}"
                )

            elif state == "WAIT_OK":
                if tx != BOOT_OK:
                    error = ERRORS.get(tx, "Неизвестный ответ")

                    raise AssertionError(
                        f"Boot error {tx}: {error}"
                    )

                print(f"BOOT_OK | cycles={cycle}")

                queue = user_input
                state = "RUNNING"

            elif state == "RUNNING":
                if int(dp.PC.value) in byte_output:
                    sys.stdout.flush()
                    sys.stdout.buffer.write(bytes([tx & 255]))
                    sys.stdout.buffer.flush()
                else:
                    print(chr(tx), end="", flush=True)

        # Проверка завершения программы.
        if int(dut.Halt.value) and not int(dut.tx_valid.value):

            if state != "RUNNING":
                raise AssertionError(
                    f"Bootloader halted: state={state}, "
                    f"PC={int(dp.PC.value)}"
                )

            print(
                f"\nHALT | cycles={cycle} "
                f"| PC={int(dp.PC.value)} "
                f"| TOS={int(dp.TOS.value)}"
            )

            return

    raise AssertionError(
        f"Timeout: {limit} cycles, "
        f"PC={int(dp.PC.value)}, "
        f"state={state}, "
        f"remaining={len(queue)}"
    )
    