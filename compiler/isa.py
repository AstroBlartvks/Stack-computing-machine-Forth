"""Представление машинного кода: опкоды, кодирование/декодирование бинаря.

Формат инструкции (32 бита):
  31..24 - opcode
  23..0  - operand (24 бита)

Спецслучай LIT: opcode-слово + следующее 32-битное слово со значением.
"""

import struct
from enum import IntEnum
from typing import TypedDict


class Opcode(IntEnum):
    """Опкоды стековой машины.

    >>> Opcode.HALT
    <Opcode.HALT: 1>
    >>> hex(Opcode.ADD)
    '0x20'
    """

    NOP = 0x00
    HALT = 0x01

    # Стек данных
    LIT = 0x10
    DUP = 0x11
    DROP = 0x12
    SWAP = 0x13
    OVER = 0x14

    # АЛУ - арифметика
    ADD = 0x20
    SUB = 0x21
    MUL = 0x22
    DIV = 0x23
    MOD = 0x24

    # АЛУ - сравнения
    EQ = 0x25
    LT = 0x26
    GT = 0x2A

    # АЛУ - логика
    AND = 0x27
    OR = 0x28
    INVERT = 0x29
    SHL = 0x2B
    SHR = 0x2C
    SAR = 0x2D

    # Память
    LOAD = 0x30
    STORE = 0x31

    # Поток управления
    JMP = 0x40
    JZ = 0x41
    CALL = 0x42
    RET = 0x43
    EXECUTE = 0x44

    # Стек возвратов
    TO_R = 0x50
    R_FROM = 0x51
    R_FETCH = 0x52

    # Системные инструкции
    ECALL = 0x60
    MRET = 0x61
    CSR_READ = 0x62
    CSR_WRITE = 0x63

    SP_GET = 0x70
    SP_SET = 0x71
    SLOAD = 0x72
    SSTORE = 0x73
    LDL = 0x74
    STL = 0x75
    LADJ = 0x76
    LSP_GET = 0x77
    LOAD8 = 0x32
    LOAD16 = 0x33
    STORE8 = 0x34
    STORE16 = 0x35
    SLOAD8 = 0x78
    SLOAD16 = 0x79
    SSTORE8 = 0x7A
    SSTORE16 = 0x7B



class CSR(IntEnum):
    MSTATUS = 0
    MEPC = 1
    MTVEC = 2
    MSCRATCH = 3
    MCAUSE = 4
    PTBR = 5
    MTVAL = 6

WRITABLE_CSRS = frozenset({
    CSR.MSTATUS,
    CSR.MEPC,
    CSR.MTVEC,
    CSR.MSCRATCH,
    CSR.PTBR,
})

class Instruction(TypedDict, total=False):
    """Одна инструкция в списке машинного кода.

    ``opcode`` и ``operand`` обязательны.
    """

    opcode: Opcode
    operand: int
    term: str
    raw: int


MNEMONICS: dict[Opcode, str] = {
    Opcode.LOAD8: "LOAD8",
    Opcode.LOAD16: "LOAD16",
    Opcode.STORE8: "STORE8",
    Opcode.STORE16: "STORE16",
    Opcode.SLOAD8: "SLOAD8",
    Opcode.SLOAD16: "SLOAD16",
    Opcode.SSTORE8: "SSTORE8",
    Opcode.SSTORE16: "SSTORE16",
    Opcode.SP_GET: "SP_GET",
    Opcode.SP_SET: "SP_SET",
    Opcode.SLOAD: "SLOAD",
    Opcode.SSTORE: "SSTORE",
    Opcode.LDL: "LDL",
    Opcode.STL: "STL",
    Opcode.LADJ: "LADJ",
    Opcode.LSP_GET: "LSP_GET",
    Opcode.NOP: "NOP",
    Opcode.HALT: "HALT",
    Opcode.LIT: "LIT",
    Opcode.DUP: "DUP",
    Opcode.DROP: "DROP",
    Opcode.SWAP: "SWAP",
    Opcode.OVER: "OVER",
    Opcode.ADD: "ADD",
    Opcode.SUB: "SUB",
    Opcode.MUL: "MUL",
    Opcode.DIV: "DIV",
    Opcode.MOD: "MOD",
    Opcode.EQ: "EQ",
    Opcode.LT: "LT",
    Opcode.GT: "GT",
    Opcode.AND: "AND",
    Opcode.OR: "OR",
    Opcode.INVERT: "INVERT",
    Opcode.SHL: "SHL",
    Opcode.SHR: "SHR",
    Opcode.SAR: "SAR",
    Opcode.LOAD: "LOAD",
    Opcode.STORE: "STORE",
    Opcode.JMP: "JMP",
    Opcode.JZ: "JZ",
    Opcode.CALL: "CALL",
    Opcode.RET: "RET",
    Opcode.EXECUTE: "EXECUTE",
    Opcode.TO_R: ">R",
    Opcode.R_FROM: "R>",
    Opcode.R_FETCH: "R@",
    Opcode.ECALL: "ECALL",
    Opcode.MRET: "MRET",
    Opcode.CSR_READ: "CSR_READ",
    Opcode.CSR_WRITE: "CSR_WRITE",
}

MNEMONIC_TO_OPCODE: dict[str, Opcode] = {mnem: op for op, mnem in MNEMONICS.items()}
_HAS_OPERAND: frozenset[Opcode] = frozenset({Opcode.JMP, Opcode.JZ, Opcode.CALL, Opcode.LDL, Opcode.STL, Opcode.LADJ})


def encode_instruction(opcode: Opcode, operand: int = 0) -> int:
    """Закодировать одну инструкцию в 32-битное слово.

    >>> hex(encode_instruction(Opcode.HALT))
    '0x1000000'
    >>> hex(encode_instruction(Opcode.JMP, 5))
    '0x40000005'
    >>> hex(encode_instruction(Opcode.DUP))
    '0x11000000'
    """
    return ((opcode & 0xFF) << 24) | (operand & 0x00FFFFFF)


def _decode_word(word: int) -> tuple[Opcode, int]:
    """Декодировать 32-битное слово в (opcode, operand)."""
    opcode_raw = (word >> 24) & 0xFF
    operand = word & 0x00FFFFFF
    if opcode_raw == Opcode.LADJ and operand & 0x800000:
        operand -= 1 << 24
    return Opcode(opcode_raw), operand


def to_bytes(code: list[Instruction]) -> bytes:
    """Сериализовать список инструкций в бинарный файл.

    LIT занимает два слова: opcode-слово + слово с 32-битным значением.

    >>> import struct
    >>> instrs: list[Instruction] = [{"opcode": Opcode.LIT, "operand": 42}, {"opcode": Opcode.HALT, "operand": 0}]
    >>> b = to_bytes(instrs)
    >>> len(b)
    12
    >>> struct.unpack('>III', b) == (0x10000000, 42, 0x01000000)
    True
    """
    words: list[int] = []
    for instr in code:
        opcode: Opcode = instr["opcode"]
        operand: int = instr.get("operand", 0)
        if "raw" in instr:
            words.append(instr["raw"])
        elif opcode == Opcode.LIT:
            words.append(encode_instruction(opcode, 0))
            words.append(operand & 0xFFFFFFFF)
        else:
            words.append(encode_instruction(opcode, operand))
    return struct.pack(f">{len(words)}I", *words)


def from_bytes(binary: bytes, *, data_offset: int | None = None) -> list[Instruction]:
    """Десериализовать бинарный файл в список инструкций.

    >>> instrs: list[Instruction] = [{"opcode": Opcode.LIT, "operand": 42}, {"opcode": Opcode.DUP, "operand": 0}]
    >>> recovered = from_bytes(to_bytes(instrs))
    >>> recovered[0]["opcode"] == Opcode.LIT and recovered[0]["operand"] == 42
    True
    >>> recovered[1]["opcode"] == Opcode.DUP
    True
    >>> len(recovered)
    2
    """
    n = len(binary) // 4
    words = list(struct.unpack(f">{n}I", binary))
    result: list[Instruction] = []
    i = 0
    while i < len(words):
        if data_offset is not None and 4*i >= data_offset:
            result.append({"opcode": Opcode.NOP, "operand": words[i], "raw": words[i]})
            i += 1
            continue
        opcode, operand = _decode_word(words[i])
        if opcode == Opcode.LIT:
            i += 1
            value = words[i] if i < len(words) else 0
            if value >= 0x80000000:
                value -= 0x100000000
            result.append({"opcode": opcode, "operand": value})
        else:
            result.append({"opcode": opcode, "operand": operand})
        i += 1
    return result


def to_hex(code: list[Instruction], *, origin: int = 0) -> str:
    """Текстовый дамп кода в формате «<addr> - <HEXCODE> - <mnemonic>».

    Адресация байтовая: каждое 32-битное слово занимает 4 байта.
    Адреса отсчитываются от origin (LIT охватывает два слова = 8 байт).

    >>> lines = to_hex([{"opcode": Opcode.JMP, "operand": 20}, {"opcode": Opcode.LIT, "operand": 42}, {"opcode": Opcode.HALT, "operand": 0}])
    >>> lines.split("\\n")[0]
    '0  - 40000014 - JMP 20'
    >>> lines.split("\\n")[1]
    '4  - 10000000 - LIT'
    >>> lines.split("\\n")[2]
    '8  - 0000002A - <value 42>'
    >>> lines.split("\\n")[3]
    '12  - 01000000 - HALT'
    """
    binary = to_bytes(code)
    n = len(binary) // 4
    words = list(struct.unpack(f">{n}I", binary))

    raw = set()
    pos = 0
    for instr in code:
        if "raw" in instr:
            raw.add(pos)
        pos += 2 if instr["opcode"] == Opcode.LIT else 1
    lines: list[str] = []
    addr = origin
    i = 0
    while i < len(words):
        word = words[i]
        if i in raw:
            lines.append(f"{addr}  - {word:08X} - DATA")
            i += 1
            addr += 4
            continue
        opcode_raw = (word >> 24) & 0xFF
        operand = word & 0x00FFFFFF
        try:
            opcode, operand = _decode_word(word)
            mnemonic = MNEMONICS[opcode]
            if opcode in (Opcode.CSR_READ, Opcode.CSR_WRITE):
                try:
                    reg_name = CSR(operand).name
                except ValueError:
                    reg_name = str(operand)

                mnemonic = f"{mnemonic} {reg_name}"

            elif opcode in _HAS_OPERAND:
                mnemonic = f"{mnemonic} {operand}"
        except ValueError:
            mnemonic = f"<unknown 0x{opcode_raw:02X}>"
        lines.append(f"{addr}  - {word:08X} - {mnemonic}")
        addr += 4
        if opcode_raw == Opcode.LIT:
            i += 1
            if i < len(words):
                val_word = words[i]
                lines.append(
                    f"{addr}  - {val_word:08X} - <value {val_word if val_word < 0x80000000 else val_word - 0x100000000}>"
                )
                addr += 4
        i += 1
    return "\n".join(lines)
