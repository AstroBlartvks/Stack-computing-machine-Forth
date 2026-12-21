import random

import cocotb
from cocotb.triggers import Timer


@cocotb.test()
async def test_address_decoder(dut):
    MMIO_START = 0xFE0
    MMIO_END = 0xFFF

    rng = random.Random(42)

    addresses = [
        rng.randint(0, MMIO_START - 1)
        for _ in range(5)
    ] + [
        rng.randint(MMIO_START, MMIO_END)
        for _ in range(5)
    ] + [
        rng.randint(MMIO_END + 1, 0xFFFFFFFF)
        for _ in range(5)
    ]

    addresses += [
        0x00000000,
        0x00000FDE,
        0x00000FDF,
        0x00000FE0,
        0x00000FE1,
        0x00000FFF,
        0x00001000,
        0xFFFFFFFF,
    ]

    for address in addresses:
        dut.address_from_MAR.value = address
        await Timer(1, unit="ns")

        actual = int(dut.select_mem_type.value)
        expected = int(MMIO_START <= address <= MMIO_END)

        actual_valid = int(dut.address_valid.value)
        expected_valid = int(address <= MMIO_END)

        assert actual == expected, (
            f"Адрес {address:#010x}: "
            f"ожидал select_mem_type={expected}, "
            f"получил {actual}"
        )

        assert actual_valid == expected_valid, (
            f"Адрес {address:#010x}: "
            f"ожидал address_valid={expected_valid}, "
            f"получил {actual_valid}"
        )

    dut._log.info(f"Все {len(addresses)} адресов проверены")