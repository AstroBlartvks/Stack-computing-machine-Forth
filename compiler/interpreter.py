import argparse
import struct
import sys
from pathlib import Path

from .isa import Opcode as O, to_bytes
from .translator import _compile_source, byte_printer

MASK = 0xFFFFFFFF


def signed(x):
    return x - (1 << 32) if x & 0x80000000 else x


class Machine:
    def __init__(self, binary, origin=0, input_data=b""):
        self.pc = origin // 4
        self.ram = {
            self.pc + i: w for i, (w,) in enumerate(struct.iter_unpack(">I", binary))
        }
        self.data = [0] * 256
        self.dsp = self.esp = 0
        self.lsp = 256
        self.r = []
        self.output = bytearray()
        self.byte_output = None
        self.input = iter(input_data)
        self.rx = next(self.input, None)
        self.steps = 0
        self.csr = [0] * 7
        self.machine = True

    @property
    def stack(self):
        return self.data[: self.dsp]

    def push(self, x):
        if self.dsp >= self.lsp:
            raise OverflowError("Столкновение DSP и LSP")
        self.data[self.dsp] = x & MASK
        self.dsp += 1

    def pop(self):
        if not self.dsp:
            raise IndexError("Пустой стек данных")
        self.dsp -= 1
        return self.data[self.dsp]

    def load(self, addr):
        if addr == 0xFFFF0003:
            return 1
        if addr == 0xFFFF0001:
            return int(self.rx is not None)
        if addr == 0xFFFF0000:
            x, self.rx = self.rx, next(self.input, None)
            return x or 0
        return self.ram.get(addr, 0)

    def store(self, addr, x):
        if addr == 0xFFFF0002:
            if self.byte_output is None or self.pc-1 in self.byte_output or x > 0x10ffff:
                self.output.append(x & 255)
            else:
                self.output.extend(chr(x).encode("utf-8", errors="replace"))
        else:
            self.ram[addr] = x

    def fetch(self):
        word = self.ram[self.pc]
        self.pc += 1
        return word

    def run(self, limit=1_000_000):
        push, pop = self.push, self.pop
        for _ in range(limit):
            self.steps += 1
            w = self.fetch()
            op, n = O(w >> 24), w & 0xFFFFFF
            if op == O.HALT:
                return self
            if op == O.NOP:
                continue
            if op == O.LIT:
                push(self.fetch())
            elif op == O.DUP:
                x = pop()
                push(x)
                push(x)
            elif op == O.DROP:
                pop()
            elif op in (O.SWAP, O.OVER):
                b, a = pop(), pop()
                if op == O.OVER:
                    push(a)
                push(b)
                push(a)
            elif op == O.INVERT:
                push(~pop())
            elif 0x20 <= op < 0x30:
                b, a = pop(), pop()
                push(alu(op, a, b))
            elif op in (O.LOAD8, O.LOAD16, O.STORE8, O.STORE16,
                        O.SLOAD8, O.SLOAD16, O.SSTORE8, O.SSTORE16):
                local = op >= O.SLOAD8
                write = op in (O.STORE8, O.STORE16, O.SSTORE8, O.SSTORE16)
                size = 1 + (op & 1)
                if self.dsp < 1 + write:
                    raise IndexError("Недостаточно значений на стеке")
                addr, lane = divmod(self.data[self.dsp - 1], 4)
                if addr >= (256 if local else 0x201000) or lane % size:
                    raise IndexError("Неверный байтовый адрес или выравнивание")
                old = self.data[addr] if local else self.load(addr)
                shift = (4 - size - lane) * 8
                mask = (1 << (size * 8)) - 1
                pop()
                if write:
                    value = (old & ~(mask << shift)) | ((pop() & mask) << shift)
                    if local:
                        self.data[addr] = value
                    else:
                        self.store(addr, value)
                else:
                    push((old >> shift) & mask)
            elif op == O.LOAD:
                push(self.load(pop()))
            elif op == O.STORE:
                self.store(pop(), pop())
            elif op == O.JMP:
                self.pc = n
            elif op == O.JZ:
                if not pop():
                    self.pc = n
            elif op in (O.CALL, O.EXECUTE):
                self.r.append(self.pc)
                self.pc = pop() if op == O.EXECUTE else n
            elif op == O.RET:
                self.pc = self.r.pop()
            elif op == O.TO_R:
                self.r.append(pop())
            elif op == O.R_FETCH:
                push(self.r[-1])
            elif op == O.R_FROM:
                push(self.r.pop())
            elif op == O.SP_GET:
                push(self.esp)
            elif op == O.SP_SET:
                if not self.dsp or self.data[self.dsp - 1] > 255:
                    raise IndexError("ESP вне банка")
                self.esp = pop()
            elif op == O.LSP_GET:
                push(self.lsp)
            elif op == O.LADJ:
                pos = self.lsp + (n - (1 << 24) if n & 0x800000 else n)
                if not self.dsp <= pos <= 256:
                    raise OverflowError("LSP вне свободной области")
                self.lsp = pos
            elif op in (O.SLOAD, O.SSTORE, O.LDL, O.STL):
                addr = self.esp if op in (O.SLOAD, O.SSTORE) else self.lsp + n
                if addr >= 256:
                    raise IndexError("Индекс за границей банка")
                if op in (O.SLOAD, O.LDL):
                    push(self.data[addr])
                else:
                    self.data[addr] = pop()
            elif op == O.CSR_READ:
                push(self.csr[n])
            elif op == O.CSR_WRITE:
                self.csr[n] = pop()
            elif op == O.ECALL:
                self.csr[1] = self.pc - 1
                self.csr[4] = 11 if self.machine else 8
                self.csr[0] = (self.csr[0] & ~1) | int(self.machine)
                self.pc, self.machine = self.csr[2], True
            elif op == O.MRET:
                self.machine = bool(self.csr[0] & 1)
                self.pc = self.csr[1]
            else:
                raise NotImplementedError(op)
            if len(self.r) > 256:
                raise OverflowError("Переполнение RStack")
        raise TimeoutError(f"PC={self.pc}, превышен лимит инструкций")


def alu(op, a, b):
    if op in (O.DIV, O.MOD):
        if not b:
            return MASK if op == O.DIV else a
        x, y = signed(a), signed(b)
        q = abs(x) // abs(y)
        if (x < 0) != (y < 0):
            q = -q
        return q if op == O.DIV else x - q * y
    return {
        O.ADD: a + b,
        O.SUB: a - b,
        O.MUL: a * b,
        O.AND: a & b,
        O.OR: a | b,
        O.EQ: -(a == b),
        O.LT: -(signed(a) < signed(b)),
        O.GT: -(signed(a) > signed(b)),
        O.SHL: a << (b & 31),
        O.SHR: a >> (b & 31),
        O.SAR: signed(a) >> (b & 31),
    }[op]


def interpret(source, path=None, input_data=b"", limit=1_000_000):
    symbols = {}
    code, origin = _compile_source(source, path, symbols, None)
    vm = Machine(to_bytes(code), origin, input_data)
    vm.byte_output = byte_printer(code, symbols)
    return vm.run(limit)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("--input", default="")
    parser.add_argument("--limit", type=int, default=1_000_000)
    parser.add_argument("--stack", action="store_true")
    args = parser.parse_args()
    vm = interpret(
        args.source.read_text(encoding="utf-8"),
        args.source,
        args.input.encode(),
        args.limit,
    )
    sys.stdout.buffer.write(vm.output)
    if args.stack:
        print(f"\nDSP={vm.dsp} LSP={vm.lsp} ESP={vm.esp} {vm.stack}", file=sys.stderr)


if __name__ == "__main__":
    main()
