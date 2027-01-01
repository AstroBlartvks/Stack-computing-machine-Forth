import re
import warnings
from dataclasses import dataclass, replace

from .forth_syntax import (
    Layout,
    PRIMITIVES,
    _TranslateError as Error,
    _literal_chars,
    member,
    name_and_index,
    structure_layout,
    MEMORY_SCOPE,
)
from .isa import Opcode as O
from .translator import Token, _TypedData, _Scope


@dataclass(frozen=True)
class Value:
    type: str = "?"
    const: int | None = None
    life: int = 0


CELL = Value("cell")
UNKNOWN = Value()
NUM = {"cell", "byte", "half", "bool", "waddr"}
OPS = {
    "sp@": O.SP_GET,
    "sp!": O.SP_SET,
    "sload": O.SLOAD,
    "sstore": O.SSTORE,
    "lsp@": O.LSP_GET,
}
HELPERS = {
    "print": "begin dup c@ dup while emit 1+ repeat 2drop",
    "get": "dup 2 >> sp! 3 and 3 swap - 8 * sload swap >> 255 and",
    "half": "dup 2 >> sp! 2 and 2 swap - 8 * sload swap >> 65535 and",
    "put": "dup 2 >> sp! 3 and 3 swap - 8 * 255",
    "puthalf": "dup 2 >> sp! 2 and 2 swap - 8 * 65535",
}
for key in ("put", "puthalf"):
    HELPERS[key] += " >r swap r@ and over << swap r> swap << invert sload and or sstore"


def action(kind, arg=0):
    tok = Token("\0" + str(kind))
    tok.action = kind, arg
    return tok


def pointer(t):
    return t.startswith(("ptr<", "stackptr<"))


def inner(t):
    return t[t.index("<") + 1 : -1]


class Analyzer:
    def __init__(self, tokens):
        self.tokens = tokens
        self.i = 0
        self.out = []
        self.env = _TypedData()
        self.constants = {}
        self.globals = {}
        self.words = {}
        self.types = dict(PRIMITIVES, bool=Layout(4, 4), waddr=Layout(4, 4))
        self.names = {id(v): k for k, v in self.types.items()}
        self.helpers = set()
        self.pending = set()
        self.pending_scope = None
        self.word = None
        self.reset()

    def reset(self):
        self.stack, self.rs, self.ctrl = [], [], []
        self.frames = [{}]
        self.depth = self.inputs = 0
        self.strict = self.dead = self.opaque = False
        self.results = []
        self.alias = None
        self.infer_outputs = False
        self.exits = []

    def next(self):
        if self.i >= len(self.tokens) or self.tokens[self.i][1] != self.scope:
            raise Error("Не хватает аргумента")
        self.i += 1
        return self.tokens[self.i - 1][0]

    def peek(self):
        return self.tokens[self.i][0] if self.i < len(self.tokens) else ""

    def emit(self, *items):
        self.out.extend(
            (str(x) if isinstance(x, int) else x, self.scope) for x in items
        )

    def helper(self, key):
        self.helpers.add(key)
        self.out.append(("\0f2_" + key, _Scope(MEMORY_SCOPE)))

    def pop(self):
        if self.stack:
            return self.stack.pop()
        if (self.strict or not self.word) and not self.dead and not self.opaque:
            raise Error("Недостаточно значений на стеке")
        self.inputs += 1
        return UNKNOWN

    def warn(self, text):
        warnings.warn(f"{self.loc}: {text}", UserWarning, stacklevel=3)

    def check(self, v, t):
        if v.type == t or "?" in (v.type, t):
            return
        if v.type in NUM and t in NUM:
            if self.types[t].size < self.types[v.type].size:
                self.narrow(v, t)
            return
        raise Error(f"Ожидался {t}, получен {v.type}")

    def narrow(self, v, t):
        mask = (1 << (8 * self.types[t].size)) - 1
        if v.const is None or not 0 <= v.const <= mask:
            self.warn(f"Возможна потеря битов при приведении к {t}")
        return mask

    def register(self, name, layout):
        if name in self.types:
            self.names.pop(id(self.types[name]), None)
        self.types[name] = layout
        self.names[id(layout)] = name
        return name

    def typename(self, name):
        if name in NUM:
            return name
        m = re.fullmatch(r"(stackptr|ptr)<(.+)>", name)
        if m:
            t = f"{m[1]}<{self.typename(m[2])}>"
            return t if t in self.types else self.register(t, Layout(4, 4))
        k = self.scope.resolve(name, self.env.types)
        if k is None:
            raise Error(f"Неизвестный тип {name}")
        return self.names[id(self.env.types[k])]

    def declare(self, name, t):
        name, layout = self.env.declarator(
            name, self.types[t], self.scope, self.constants
        )
        if layout.element and layout is not self.types[t]:
            name_type = f"{t}[{layout.count}]"
            t = (
                name_type
                if name_type in self.types
                else self.register(name_type, layout)
            )
        return name, t

    def define(self, tok):
        if self.word:
            raise Error("Тип объявляется вне слова")
        if tok == "typedef":
            base = self.typename(self.next())
            name, t = self.declare(self.next(), base)
            layout = replace(self.types[t])
        else:
            name = self.next()
        key = self.scope.qualify(name)
        if key in self.env.types or name in NUM:
            raise Error(f"Повторный тип {name}")
        full = ".".join(filter(None, key))
        if tok == "struct":
            self.env.types[key] = Layout(0, 1)
            self.register(full, self.env.types[key])
            fields = []
            while self.peek() != "endstruct":
                t = self.typename(self.next())
                if not self.types[t].size:
                    raise Error("Рекурсивное поле требует указателя")
                field, t = self.declare(self.next(), t)
                fields.append((field, self.types[t]))
            self.next()
            layout = structure_layout(fields)
        self.env.types[key] = layout
        self.register(full, layout)
        if self.scope.modern:
            self.emit(action("type", (name, layout)))

    def bind(self, name, v, obj=False):
        if not self.word or not name.isidentifier() or name in self.frames[-1]:
            raise Error(f"Недопустимое или повторное локальное имя {name}")
        n = (self.types[v.type].size + 3) // 4 if obj else 1
        self.depth += n
        if self.depth > 256:
            raise Error("Локальный стек больше 256 слов")
        self.emit(action(O.LADJ, -n))
        if obj:
            v = Value(f"stackptr<{v.type}>", life=len(self.frames))
        else:
            self.emit(action(O.STL))
        self.frames[-1][name] = (self.depth, v, obj)

    def start(self):
        if self.word:
            raise Error("Вложенное определение")
        name = self.next()
        self.word = self.scope.qualify(name)
        self.main = self.stack, self.rs, self.inputs, self.opaque, self.dead
        self.reset()
        self.infer_outputs = "stack_associate" in self.pending
        self.emit(":", name)
        if self.peek() == "{:":
            self.next()
            args = []
            while self.peek() != "--":
                args.append((self.typename(self.next()), self.next()))
            self.next()
            while self.peek() != ":}":
                self.results.append(self.typename(self.next()))
            self.next()
            self.strict = "signature" not in self.pending
            for t in [*(t for t, _ in args), *self.results]:
                if self.types[t].fields or self.types[t].element:
                    raise Error("Для составного типа нужен указатель")
            self.words[self.word] = (
                [t for t, _ in args],
                [] if self.infer_outputs else self.results,
                self.strict and not self.infer_outputs,
            )
            for t, n in reversed(args):
                self.bind(n, Value(t))
        self.pending.clear()

    def finish(self, tok):
        if not self.word or (tok == ";" and self.ctrl):
            raise Error("Незакрытая конструкция или возврат вне слова")
        if not self.dead:
            if any(v.life for v in self.stack + self.rs):
                raise Error("Локальный указатель покидает слово")
            if self.infer_outputs:
                if self.rs:
                    raise Error("Нарушен баланс стека возвратов")
                effect = self.inputs, tuple(v.type for v in self.stack)
                self.exits.append(None if self.opaque else effect)
            elif self.strict and not self.opaque:
                if len(self.stack) != len(self.results) or self.rs:
                    raise Error(
                        f"Нарушена сигнатура, ожидалось {len(self.results)} результатов"
                    )
                for v, t in zip(self.stack, self.results):
                    self.check(v, t)
            if self.opaque and self.word in self.words:
                args, results, _ = self.words[self.word]
                self.words[self.word] = args, results, False
            if self.depth:
                self.emit(action(O.LADJ, self.depth))
        self.emit(tok)
        if tok != ";":
            self.dead = True
            return
        if self.infer_outputs:
            args = self.words.get(self.word, ([], [], False))[0]
            if self.exits and self.exits[0] is not None and len(set(self.exits)) == 1:
                extra, outputs = self.exits[0]
                self.words[self.word] = ["?"] * extra + args, list(outputs), True
            else:
                self.words[self.word] = args, [], False
        elif self.word not in self.words:
            self.words[self.word] = (
                ["?"] * self.inputs,
                [v.type for v in self.stack],
                not self.opaque and not self.dead,
            )
        self.word = None
        self.reset()
        self.stack, self.rs, self.inputs, self.opaque, self.dead = self.main

    def state(self):
        return self.stack[:], self.rs[:], self.dead, self.inputs, self.opaque

    def merge(self, state):
        a, b, dead, inputs, opaque = state
        if self.dead:
            self.stack, self.rs, self.dead, self.inputs, self.opaque = state
        elif not dead:
            if opaque or self.opaque:
                self.opaque = True
                self.stack.clear()
                return
            if len(a) - inputs != len(self.stack) - self.inputs or len(b) != len(
                self.rs
            ):
                if self.strict and not self.infer_outputs:
                    raise Error("Несовместимая глубина стека в ветках")
                self.opaque = True
                self.stack.clear()
                return
            for old, new in ((a, self.stack), (b, self.rs)):
                for j, (x, y) in enumerate(zip(old, new)):
                    if self.infer_outputs and x.type != y.type:
                        self.opaque = True
                        new[j] = Value("?", life=max(x.life, y.life))
                        continue
                    self.check(x, y.type)
                    if x != y:
                        new[j] = Value(y.type, life=max(x.life, y.life))

    def control(self, tok):
        if tok in ("if", "while", "until"):
            self.pop()
        if tok in ("if", "begin"):
            self.ctrl.append((tok, self.depth, self.state(), None))
            self.frames.append({})
        else:
            if not self.ctrl:
                raise Error("Лишний переход")
            kind, depth, entry, other = self.ctrl.pop()
            if (
                tok
                not in {
                    "if": ("else", "then"),
                    "else": ("then",),
                    "begin": ("until", "again", "while"),
                    "while": ("repeat",),
                }[kind]
            ):
                raise Error(f"После {kind} недопустимо {tok}")
            if tok == "while":
                self.ctrl.append(
                    (tok, depth, entry, (self.state(), self.depth - depth))
                )
                self.emit(tok)
                return
            if not self.dead and any(
                v.life >= len(self.frames) for v in self.stack + self.rs
            ):
                raise Error("Указатель переживает локальный объект")
            if self.depth > depth and not self.dead:
                self.emit(action(O.LADJ, self.depth - depth))
            self.depth = depth
            self.frames.pop()
            if tok == "else":
                self.ctrl.append((tok, depth, entry, self.state()))
                self.frames.append({})
                self.stack, self.rs, self.dead, self.inputs, self.opaque = entry
            else:
                self.merge(other if tok == "then" and other else entry)
                if tok == "repeat":
                    state, released = other
                    self.stack, self.rs, self.dead, self.inputs, self.opaque = state
                    if any(v.life > len(self.frames) for v in self.stack + self.rs):
                        raise Error("Указатель переживает цикл")
                    self.emit(tok)
                    if released:
                        self.emit(action(O.LADJ, released))
                    return
                if tok == "again":
                    self.dead = True
        self.emit(tok)

    def memory(self, write, direct=None):
        p = self.pop()
        t = inner(p.type) if pointer(p.type) else "?"
        if p.type.startswith("strvar:"):
            t = p.type[7:]
        if write:
            v = self.pop()
            self.check(v, t)
            if v.life and (not p.life or v.life > p.life):
                raise Error("Сохранение локального указателя за пределами области")
        else:
            self.stack.append(Value(t, life=p.life if t.startswith("stackptr<") else 0))
        op = "!" if write else "@"
        if not pointer(p.type):
            self.emit(op)
            return
        layout = self.types[t]
        if layout.fields or layout.element:
            raise Error("Укажите поле или индекс объекта")
        if direct is not None:
            slot, sub = divmod(direct, 4)
            if layout.size == 4:
                self.emit(action(O.STL if write else O.LDL, slot))
            else:
                shift = (4 - sub - layout.size) * 8
                mask = (1 << (layout.size * 8)) - 1
                if write:
                    self.emit(
                        mask,
                        "and",
                        shift,
                        "<<",
                        action(O.LDL, slot),
                        mask << shift,
                        "invert",
                        "and",
                        "or",
                        action(O.STL, slot),
                    )
                else:
                    self.emit(action(O.LDL, slot), shift, ">>", mask, "and")
        elif p.type.startswith("ptr<"):
            if layout.size == 4:
                self.emit(2, ">>", op)
            else:
                self.emit(("c" if layout.size == 1 else "w") + op)
        elif layout.size == 4:
            self.emit(2, ">>", action(O.SP_SET), action(O.SSTORE if write else O.SLOAD))
        else:
            self.helper(
                {
                    (1, False): "get",
                    (1, True): "put",
                    (2, False): "half",
                    (2, True): "puthalf",
                }[layout.size, write]
            )

    def reference(self, tok):
        parts = re.split(r"\.(?![^\[\]]*\])", tok)
        for k in range(len(parts), 0, -1):
            root = ".".join(parts[:k])
            m = re.fullmatch(r"([^\[\]]+)(?:\[([^\]]*)\])?", root)
            if not m:
                continue
            name, index = m.groups()
            local = next((f[name] for f in reversed(self.frames) if name in f), None)
            key = self.scope.resolve(name, self.globals)
            alias = self.alias and name == self.alias[0]
            if local or key or alias:
                break
        else:
            return False
        offset = 0
        direct = False
        if alias:
            v = self.alias[1]
            self.emit(name)
        elif local:
            d, v, obj = local
            if obj:
                offset = 4 * (self.depth - d)
                direct = True
            else:
                self.emit(action(O.LDL, self.depth - d))
        else:
            v = self.globals[key]
            self.emit(name)
        if index is not None or k < len(parts):
            if not pointer(v.type):
                raise Error(f"{name} не является указателем")
            layout = self.types[inner(v.type)]
            if index is not None:
                if layout.element is None:
                    raise Error("Ожидался массив")
                if index == "":
                    idx = self.pop()
                    if pointer(idx.type):
                        raise Error("Индекс должен быть числом")
                    n = idx.const
                    if n is not None and not 0 <= n < layout.count:
                        raise Error(f"Индекс {n} вне границ массива")
                    if (
                        direct
                        and n is not None
                        and self.out
                        and self.out[-1][0] == str(n)
                    ):
                        self.out.pop()
                        offset += n * layout.element.size
                    else:
                        if direct:
                            self.emit(action(O.LSP_GET), 2, "<<")
                            direct = False
                        self.emit("swap", layout.element.size, "*", "+")
                else:
                    n = self.env.number(index, self.scope, self.constants)
                    if not 0 <= n < layout.count:
                        raise Error("Индекс вне границ массива")
                    offset += n * layout.element.size
                layout = layout.element
            delta, prop, leaf = member(
                layout,
                parts[k:],
                lambda x: self.env.number(x, self.scope, self.constants),
                on_type=False,
            )
            if prop:
                if not direct:
                    self.emit("drop")
                self.emit(delta)
                self.stack.append(Value("cell", delta))
                return True
            offset += delta
            v = Value(
                v.type.split("<")[0] + "<" + self.names[id(leaf)] + ">", life=v.life
            )
        self.stack.append(v)
        if direct:
            if self.peek() in ("@", "!"):
                self.memory(self.next() == "!", offset)
                return True
            self.emit(action(O.LSP_GET), 2, "<<")
        if offset:
            self.emit(offset, "+")
        return True

    def string(self, lit, name=None):
        if lit.startswith("'"):
            data = b"".join(
                bytes([ord(c)]) if raw else c.encode("utf-8")
                for c, raw in _literal_chars(lit[1:-1])
            )
            data.decode("utf-8")
            self.emit(action("bytes", data + b"\0"))
            t = "ascii" if data.isascii() else "utf8"
        elif lit.startswith('"'):
            self.emit('S" ' + lit[1:])
            t = "words"
        else:
            raise Error("Ожидалась строка")
        if name:
            self.globals[self.scope.qualify(name)] = Value("strvar:" + t)
            self.emit(name, "!")
        else:
            self.print_value(Value(t))

    def print_value(self, v):
        if v.type in ("ascii", "utf8"):
            if v.type == "utf8":
                self.warn(
                    "Строка содержит не-ASCII символы, нужен терминал с поддержкой UTF-8"
                )
            self.helper("print")
        elif v.type == "words":
            self.emit(action("print"))
        else:
            self.emit(".")

    def cast(self, t):
        v = self.pop()
        if pointer(t) and pointer(v.type) and t.split("<")[0] != v.type.split("<")[0]:
            raise Error("Несовместимые адресные пространства")
        layout = self.types[t]
        if layout.fields or layout.element:
            raise Error("Нельзя привести одну ячейку к составному объекту")
        n = v.const
        if layout.size < 4:
            mask = self.narrow(v, t)
            self.emit(mask, "and")
            n = None if n is None else n & mask
        if v.type == "waddr" and t.startswith("ptr<"):
            self.emit(2, "<<")
            n = None
        if v.type.startswith("ptr<") and t == "waddr":
            self.emit(2, ">>")
            n = None
        self.stack.append(Value(t, n, v.life))

    def builtin(self, tok):
        s = self.stack
        pop = self.pop
        if tok in ("dup", "over", "swap", "rot", "nip", "2dup", "2drop"):
            src, dst = {
                "dup": ("a", "aa"),
                "over": ("ab", "aba"),
                "swap": ("ab", "ba"),
                "rot": ("abc", "bca"),
                "nip": ("ab", "b"),
                "2dup": ("ab", "abab"),
                "2drop": ("ab", ""),
            }[tok]
            values = {k: pop() for k in reversed(src)}
            s.extend(values[k] for k in dst)
        elif tok in ("drop", "emit", "sp!", "sstore"):
            v = pop()
            if tok == "emit" and v.type == "utf8":
                self.warn("Для строки требуется вывод UTF-8")
        elif tok in ("key", "sp@", "lsp@", "sload"):
            s.append(CELL)
        elif tok == ">r":
            self.rs.append(pop())
        elif tok in ("r>", "r@"):
            if self.strict and not self.rs:
                raise Error("Пустой стек возвратов")
            s.append(
                (self.rs.pop() if tok == "r>" else self.rs[-1]) if self.rs else UNKNOWN
            )
        elif tok in "+ - * / mod = <> < > <= >= and or << >> |>>".split():
            b, a = pop(), pop()
            if tok in ("=", "<>", "<", ">", "<=", ">="):
                self.check(a, b.type)
                s.append(Value("bool"))
            elif tok in ("+", "-") and pointer(a.type) and b.type in NUM:
                s.append(replace(a, const=None))
            elif tok == "-" and pointer(a.type) and a.type == b.type:
                s.append(CELL)
            else:
                if pointer(a.type) or pointer(b.type):
                    raise Error("Недопустимая операция над указателями")
                s.append(CELL)
        elif tok in "negate invert 0= 1+ 1- 2* cell+ char+ cells chars".split():
            v = pop()
            s.append(Value("bool") if tok == "0=" else replace(v, const=None))
        elif tok in (
            "c@",
            "w@",
            "cell@",
            "c!",
            "w!",
            "cell!",
            "c+!",
            "c-!",
            "+!",
            "-!",
        ):
            if pop().type.startswith("stackptr<"):
                raise Error("Для локального объекта используйте @ или !")
            if tok.endswith("!"):
                pop()
            else:
                s.append(Value({"c@": "byte", "w@": "half", "cell@": "cell"}[tok]))
        elif tok == "execute":
            pop()
            self.opaque = True
            s.clear()
        elif tok not in ("nop", "cr", "ecall", "halt"):
            return False
        self.emit(action(OPS[tok]) if tok in OPS else tok)
        return True

    def step(self, tok):
        scope = self.scope
        key = scope.qualify
        if self.pending and tok not in (":", "#ignore"):
            raise Error("После директивы требуется определение")
        if tok in ("#lang", "FORTH2"):
            raise Error("Недопустимая директива")
        if tok == "halt":
            self.emit(tok)
            self.dead = True
        elif tok == "#ignore":
            attr = self.next()
            if self.word or attr not in ("signature", "stack_associate"):
                raise Error("Ожидалось #ignore signature или #ignore stack_associate перед словом")
            self.pending.add(attr)
            self.pending_scope = scope
        elif tok == ":":
            self.start()
        elif tok in (";", "exit", "mret") and self.word:
            self.finish(tok)
        elif tok in ("struct", "typedef"):
            self.define(tok)
        elif tok in ("let", "local"):
            if not self.word:
                raise Error(f"{tok} допустим только внутри слова")
            if tok == "let":
                self.bind(self.next(), self.pop())
            else:
                t = self.typename(self.next())
                name, t = self.declare(self.next(), t)
                self.bind(name, Value(t), True)
        elif tok == "assign":
            type_name = self.next()
            t = self.typename(type_name)
            name = self.next()
            v = self.pop()
            if v.type.startswith("stackptr<"):
                raise Error("assign принимает адрес RAM")
            self.alias = name, Value(f"ptr<{t}>")
            self.emit("assign", type_name, name)
        elif tok == "as":
            self.cast(self.typename(self.next()))
        elif tok in (
            "begin",
            "while",
            "repeat",
            "again",
            "until",
            "if",
            "else",
            "then",
        ):
            self.control(tok)
        elif tok == "static_string":
            name = self.next()
            self.emit("variable", name)
            self.string(self.next(), name)
        elif tok.startswith(".b'"):
            self.string("'" + tok[3:-1].removeprefix(" ") + "'")
        elif tok.startswith(('S" ', '." ')):
            if tok.startswith("S"):
                self.stack.append(Value("words"))
            self.emit(tok)
        elif tok == ".":
            self.print_value(self.pop())
        elif tok in ("@", "!"):
            self.memory(tok == "!")
        elif tok in ("variable", "constant"):
            name = self.next()
            if tok == "variable":
                self.globals[key(name)] = Value("waddr")
            else:
                self.constants[key(name)] = self.pop().const
            self.emit(tok, name)
        elif tok in ("'", "[char]", "[CHAR]"):
            self.emit(tok, self.next())
            self.stack.append(CELL)
        elif tok == "allot":
            self.pop()
            self.emit(tok)
        elif self.peek() in ("csr@", "csr!"):
            op = self.next()
            if op == "csr@":
                self.stack.append(CELL)
            else:
                self.pop()
            self.emit(tok, op)
        elif tok.lower() in ("ladj", "ldl", "stl"):
            n = int(self.next(), 0)
            if tok.lower() == "ldl":
                self.stack.append(CELL)
            elif tok.lower() == "stl":
                self.pop()
            if (
                not (-256 if tok.lower() == "ladj" else 0)
                <= n
                <= (256 if tok.lower() == "ladj" else 255)
            ):
                raise Error("Недопустимый операнд")
            self.emit(action(O[tok.upper()], n))
        elif self.reference(tok):
            pass
        elif self.builtin(tok.lower()):
            pass
        elif (sym := scope.resolve(tok, self.words)) is not None:
            args, res, known = self.words[sym]
            life = 0
            for t in reversed(args):
                actual = self.pop()
                self.check(actual, t)
                life = max(life, actual.life)
            if not known:
                if self.strict and not self.opaque:
                    self.warn(
                        f"Эффект слова {tok} не доказан, проверка результата неполная"
                    )
                self.opaque = True
                self.stack.clear()
            self.stack.extend(
                Value(t, life=life if t.startswith("stackptr<") else 0)
                for t in res
            )
            self.emit(tok)
        elif (sym := scope.resolve(tok, self.constants)) is not None:
            self.stack.append(Value("cell", self.constants[sym]))
            self.emit(tok)
        elif tok in NUM or pointer(tok) or scope.resolve(tok, self.env.types):
            t = self.typename(tok)
            decl = self.next()
            if decl == "sizeof":
                size = self.types[t].size
                self.stack.append(Value("cell", size))
                self.emit(size)
            else:
                if self.word:
                    raise Error("Для локального объявления требуется local")
                name, full = self.declare(decl, t)
                self.globals[key(name)] = Value(f"ptr<{full}>")
                self.emit(action("type", (tok, self.types[t])), tok, decl)
        elif (
            "." in tok
            and (layout := self.env.type_of(scope, tok.rsplit(".", 1)[0]))
            and tok.rsplit(".", 1)[1] in ("size", "align")
        ):
            value = getattr(layout, tok.rsplit(".", 1)[1])
            self.emit(value)
            self.stack.append(Value("cell", value))
        elif "." in tok and self.env.type_of(scope, tok.split(".")[0]):
            self.pop()
            self.emit(tok)
            self.stack.append(UNKNOWN)
        elif tok in ("exit", "mret"):
            self.emit(tok)
        else:
            try:
                n = int(tok, 0)
            except ValueError:
                raise Error(f"Неизвестное слово {tok}") from None
            self.stack.append(Value("cell", n))
            self.emit(tok)

    def legacy(self, tok):
        scope = self.scope
        if tok == "struct":
            self.define(tok)
        elif tok in (":", "variable", "constant"):
            name = self.next()
            key = scope.qualify(name)
            if tok == ":":
                self.words[key] = ([], [], False)
            elif tok == "variable":
                self.globals[key] = Value("waddr")
            else:
                try:
                    self.constants[key] = int(self.tokens[self.i - 3][0], 0)
                except ValueError:
                    pass
        elif tok in ("'", "[char]", "[CHAR]"):
            self.next()
        elif tok == "assign":
            self.next()
            self.next()
        elif (layout := self.env.type_of(scope, tok)) and not self.old_word:
            name, t = self.declare(self.next(), self.names[id(layout)])
            self.globals[scope.qualify(name)] = Value(f"ptr<{t}>")
        if tok in (":", ";"):
            self.old_word = tok == ":"

    def run(self):
        self.old_word = False
        while self.i < len(self.tokens):
            start = self.i
            tok, self.scope = self.tokens[start]
            self.i += 1
            self.loc = getattr(tok, "location", tok)
            if self.pending and self.scope != self.pending_scope:
                raise Error(f"{self.loc}: директива перед границей файла")
            try:
                if self.scope.modern:
                    self.step(tok)
                else:
                    self.legacy(tok)
                    self.out.extend(self.tokens[start : self.i])
            except (Error, ValueError, KeyError, IndexError) as exc:
                raise Error(f"{self.loc}: {exc}") from exc
        if self.pending or self.word or self.ctrl:
            raise Error(f"{self.loc}: незакрытая конструкция")
        helpers = []
        for name in sorted(self.helpers):
            for w in [":", "\0f2_" + name, *HELPERS[name].split(), ";"]:
                helpers.append(
                    (action(OPS[w]) if w in OPS else w, _Scope(MEMORY_SCOPE))
                )
        return helpers + self.out


def lower(tokens):
    return Analyzer(tokens).run()
