import operator
import random

import cocotb
from cocotb.triggers import Timer


MASK = 0xFFFFFFFF
TRUE = MASK
FALSE = 0


def signed(value):
    if value & 0x80000000:
        return value - 2**32
    return value


async def check(alu, op, a, b, result, carry=0):
    alu.a.value = a
    alu.b.value = b
    alu.alu_op.value = op

    await Timer(1, unit="ns")

    actual = int(alu.result.value), int(alu.carry_out.value)

    assert actual == (result, carry), (
        f"op={op:#x}, a={a:#010x}, b={b:#010x}: "
        f"результат={actual[0]:#010x}, carry={actual[1]}, "
        f"ожидаемое={result:#010x}, carry={carry}"
    )


@cocotb.test()
async def test_arithmetic(alu):
    await check(alu, 0x0, MASK, 1, 0, 1)
    await check(alu, 0x0, MASK, MASK, 0xFFFFFFFE, 1)
    await check(alu, 0x0, 0x7FFFFFFF, 1, 0x80000000)

    await check(alu, 0x1, 0, 1, MASK, 1)
    await check(alu, 0x1, 0, MASK, 1, 1)
    await check(alu, 0x1, MASK, 1, 0xFFFFFFFE)
    await check(alu, 0x1, MASK, MASK, 0)


@cocotb.test()
async def test_bitwise(alu):
    a, b = 0xAAAA5555, 0xF0F00F0F

    await check(alu, 0x0, MASK, 1, 0, 1)

    await check(alu, 0x2, a, b, 0xA0A00505)
    await check(alu, 0x3, a, b, 0xFAFA5F5F)
    await check(alu, 0x4, a, b, 0x5A5A5A5A)

    await check(alu, 0xB, a, b, 0x5555AAAA)
    await check(alu, 0xB, 0, 0, MASK)
    await check(alu, 0xB, MASK, 0, 0)


@cocotb.test()
async def test_shifts(alu):
    for amount, left, right, arithmetic in (
        (0,    0x80000001, 0x80000001, 0x80000001),
        (1,    0x00000002, 0x40000000, 0xC0000000),
        (31,   0x80000000, 0x00000001, 0xFFFFFFFF),
        (32,   0x80000001, 0x80000001, 0x80000001),
        (MASK, 0x80000000, 0x00000001, 0xFFFFFFFF),
    ):
        await check(alu, 0x5, 0x80000001, amount, left)
        await check(alu, 0x6, 0x80000001, amount, right)
        await check(alu, 0xC, 0x80000001, amount, arithmetic)

    # SAR положительного числа
    await check(alu, 0xC, 0x40000000, 1, 0x20000000)


@cocotb.test()
async def test_signed_comparisons(alu):
    negative = 0x80000000
    positive = 0x7FFFFFFF

    for op, smaller, greater, equal in (
        (0x7, TRUE,  FALSE, FALSE),
        (0x8, FALSE, TRUE,  FALSE),
        (0x9, FALSE, FALSE, TRUE),
        (0xA, TRUE,  TRUE,  FALSE),
    ):
        await check(alu, op, negative, positive, smaller)
        await check(alu, op, positive, negative, greater)
        await check(alu, op, negative, negative, equal)


@cocotb.test()
async def test_undefined_opcodes(alu):
    for op in range(0xD, 0x10):
        await check(alu, 0x0, MASK, MASK, 0xFFFFFFFE, 1)
        await check(alu, op, MASK, MASK, 0)


@cocotb.test()
async def test_random_operands(alu):
    rng = random.Random(0xA1)

    operations = (
        operator.add,
        operator.sub,
        operator.and_,
        operator.or_,
        operator.xor,
        lambda a, b: a << (b & 31),
        lambda a, b: a >> (b & 31),
        lambda a, b: TRUE if signed(a) < signed(b) else FALSE,
        lambda a, b: TRUE if signed(a) > signed(b) else FALSE,
        lambda a, b: TRUE if a == b else FALSE,
        lambda a, b: TRUE if a != b else FALSE,
        lambda a, b: ~a,
        lambda a, b: signed(a) >> (b & 31),
    )

    for _ in range(128):
        a = rng.getrandbits(32)
        b = rng.getrandbits(32)

        for op, operation in enumerate(operations):
            value = operation(a, b)

            carry = (value >> 32) & 1 if op in (0x0, 0x1) else 0

            await check(alu, op, a, b, value & MASK, carry)