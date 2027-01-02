import cocotb
from cocotb.triggers import Timer

OPCODES = {
    **dict.fromkeys(range(0x70, 0x78), 85),
    0x00: 5,    # NOP
    0x01: 6,    # HALT

    0x10: 7,    # LIT
    0x11: 12,   # DUP
    0x12: 13,   # DROP
    0x13: 15,   # SWAP
    0x14: 16,   # OVER

    0x20: 18,   # ADD
    0x21: 20,   # SUB
    0x22: 60,   # MUL
    0x23: 63,   # DIV
    0x24: 66,   # MOD

    0x25: 22,   # EQ
    0x26: 24,   # LT
    0x2A: 26,   # GT

    0x27: 28,   # AND
    0x28: 30,   # OR
    0x29: 32,   # INVERT
    0x2B: 34,   # SHL
    0x2C: 36,   # SHR
    0x2D: 38,   # SAR

    0x32: 40, 0x33: 40, 0x34: 76, 0x35: 76,
    0x78: 85, 0x79: 85, 0x7A: 86, 0x7B: 86,
    0x30: 40,   # LOAD
    0x31: 76,   # STORE

    0x40: 47,   # JMP
    0x41: 48,   # JZ
    0x42: 50,   # CALL
    0x43: 51,   # RET
    0x44: 53,   # EXECUTE

    0x50: 55,   # TO_R
    0x51: 57,   # R_FROM
    0x52: 59,   # R_FETCH

    0x60: 75,   #ECALL MM
    0x61: 70,   #MRET
    0x62: 71,   #CSR_READ
    0x63: 72,   #CSR_WRITE
}

U_ILLEGAL = 74


async def check(dut, opcode, expected, mode=1, operand=1):
    dut.opcode.value = opcode
    dut.MODE.value = mode
    dut.csr_operand.value = operand

    await Timer(1, unit="ns")

    actual = int(dut.MPC_OF_OPCODE.value)

    assert actual == expected, (
        f"opcode={opcode:#04x}, MODE={mode}, "
        f"ожидал mPC={expected}, получил mPC={actual}"
    )


@cocotb.test()
async def test_known_opcodes(dut):
    for opcode, expected in OPCODES.items():
        await check(dut, opcode, expected)

    dut._log.info(
        f"Все {len(OPCODES)} известных инструкций проверены"
    )


@cocotb.test()
async def test_unknown_opcodes(dut):
    count = 0

    for opcode in range(256):
        if opcode not in OPCODES:
            await check(dut, opcode, U_ILLEGAL)
            count += 1

    dut._log.info(
        f"Все {count} неизвестных opcode проверены"
    )

@cocotb.test()
async def test_privileges(dut):
    await check(dut, 0x60, 69, mode=0)
    await check(dut, 0x60, 75, mode=1)

    for op in (0x01, 0x61, 0x62, 0x63):
        await check(dut, op, U_ILLEGAL, mode=0)

    for addr in (0, 1, 2, 3, 4, 5, 6, 7, 8, 11, 0xFFFFFF):
        read = 71 if addr <= 6 else U_ILLEGAL
        write = 72 if addr in (0, 1, 2, 3, 5) else U_ILLEGAL

        await check(dut, 0x62, read, operand=addr)
        await check(dut, 0x63, write, operand=addr)
