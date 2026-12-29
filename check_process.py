"""Минимальная модель для теста process.fth. CSR и таймер читаются как ноль."""
from compiler.translator import translate
from compiler.isa import to_bytes
import struct
output = []
s = translate(open('programs/test_process.fth').read(), source_path='os/test_process.fth')
m = {k:w[0] for k,w in enumerate(struct.iter_unpack(">I",to_bytes(s)))}
i = len(m)
banks = [0]*4096
address = 0
print('words', i)
m[4294901763] = 1
pc = 0
d = []
r = []
push = d.append
pop = d.pop

def si(a):
    return a - 4294967296 if a >= 2147483648 else a
for t in range(3000000):
    a = m[pc]
    o = a >> 24
    v = a & 16777215
    pc += 1
    if o == 1:
        break
    elif o == 16:
        push(m[pc])
        pc += 1
    elif o == 17:
        push(d[-1])
    elif o == 18:
        pop()
    elif o == 19:
        d[-2:] = d[-2:][::-1]
    elif o == 20:
        push(d[-2])
    elif o == 41:
        push(~pop() & 4294967295)
    elif 32 <= o <= 45:
        b = pop()
        a = pop()
        push(int({32: a + b, 33: a - b, 34: a * b, 35: a // (b or 1), 36: a % (b or 1), 37: -(a == b), 38: -(si(a) < si(b)), 39: a & b, 40: a | b, 42: -(si(a) > si(b)), 43: a << (b & 31), 44: a >> (b & 31), 45: si(a) >> (b & 31)}[o]) & 4294967295)
    elif o == 48:
        reg=pop()
        if reg==0xffff0201:
            push(banks[address])
            address+=1
        else:
            push(m.get(reg,0))
    elif o == 49:
        b = pop()
        a = pop()
        if b==0xffff0200:
            address=a
        elif b==0xffff0201:
            banks[address]=a
            address+=1
        m[b] = a
        if b == 4294901762:
            output.append(chr(a))
            print(chr(a), end='')
    elif o == 64:
        pc = v
    elif o == 65:
        if not pop():
            pc = v
    elif o == 66:
        r.append(pc)
        pc = v
    elif o == 67:
        pc = r.pop()
    elif o == 80:
        r.append(pop())
    elif o == 81:
        push(r.pop())
    elif o == 82:
        push(r[-1])
    elif o == 98:
        push(0)
    elif o == 99:
        pop()
    else:
        raise Exception(pc, o)
print('pc', pc, t, 'stack', d, 'R', r)
if not ('PASS 92' in ''.join(output) and (not d) and (not r) and (i <= 12288) and (o == 1)):
    raise SystemExit('test failed')
