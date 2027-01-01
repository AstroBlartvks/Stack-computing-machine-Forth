from pathlib import Path
import struct
import warnings

import pytest

from compiler.forth_syntax import _TranslateError
from compiler.interpreter import interpret
from compiler.isa import Opcode, to_bytes, from_bytes, to_hex
from compiler.translator import translate

LANG = "#lang FORTH2\n"
ROOT = Path(__file__).resolve().parents[1]


def run(body):
    vm = interpret(LANG + body)
    assert vm.lsp == 256 and not vm.r
    return vm


def test_examples():
    for path in (ROOT / "programs").glob("forth2*.fth"):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            vm = interpret(path.read_text(encoding="utf-8"), path)
        if path.stem == "forth2":
            assert vm.output == b"Result: 30\nFORTH2 works!"
        else:
            assert vm.stack == [10, 7, 1000, 255, 42, 120]
            assert vm.output == "Привет\nForth\n".encode()


@pytest.mark.parametrize(
    "body,expected",
    [
        (": minus {: cell a cell b -- cell :} a b - ; 7 3 minus", [4]),
        (": f 1 let a 1 if 20 let a a else 3 then a ; f", [20, 1]),
        (": f {: cell x -- cell :} x if 5 let y y exit then 7 ; 0 f 1 f", [7, 5]),
        (": f 0 begin 5 let n 1+ dup n = until ; f", [5]),
        (": f 4 begin 1 let n dup while n - repeat ; f", [0]),
        (": f 4 begin dup while 1 let n n - repeat ; f", [0]),
        ("struct P cell x endstruct P obj : f assign P p 42 p.x ! p.x @ ; obj f", [42]),
        (
            "struct P byte a half b cell c endstruct P.size P.align P.b.offset",
            [8, 4, 2],
        ),
        (
            "typedef byte A[5] A.size A sizeof : f local A buf 255 4 buf[] ! buf[4] @ ; f",
            [5, 5, 255],
        ),
        (
            "struct P cell x endstruct : f {: cell i -- cell :} local P a[5] 17 i a[].x ! a[2].x @ ; 2 f",
            [17],
        ),
        (
            "struct P cell x endstruct struct Q P p endstruct : f local Q q 123 q.p.x ! q.p.x @ ; f",
            [123],
        ),
        (
            "struct P ptr<P> next cell x endstruct P p P q q p.next ! 13 q.x ! : f p.next @ let r r.x @ ; f",
            [13],
        ),
        (
            "struct H byte x byte y half z endstruct H h 1 h.x ! 2 h.y ! 999 h.z ! h.x @ h.y @ h.z @",
            [1, 2, 999],
        ),
        ("variable v v as ptr<cell> 9 swap ! v @", [9]),
        ("7 8 0 sp! sload 42 sstore sp@ lsp@", [42, 8, 7, 0, 256]),
        ("ladj -1 33 stl 0 ldl 0 ladj 1", [33]),
        ("#ignore signature : f {: cell a -- :} local cell b a b ! b @ ; 2 f", [2]),
        (": old 123 ; ' old execute", [123]),
        ("[char] A c'B' u'Я'", [65, 66, 1071]),
    ],
)
def test_program(body, expected):
    assert run(body).stack == expected


@pytest.mark.parametrize(
    "src",
    [
        "local cell v",
        "2 let a",
        ": f local cell x x ;",
        ": f 1 if local cell x then x @ ;",
        ": f 1 let a 2 let a ;",
        ": f local byte a[2] 2 a[] @ ;",
        ": f local byte a[2] -1 a[] @ ;",
        ": f local byte a[1025] ;",
        ": f {: -- cell :} ;",
        ": f {: -- :} drop ;",
        ": f {: cell x -- cell :} x if 1 else 2 3 then ;",
        "typedef cell PID typedef cell FD : k {: PID x -- :} ; 1 as FD k",
        "struct P cell x endstruct : k {: ptr<P> p -- :} ; : f local P p p k ;",
        ": f local cell a a as ptr<cell> ;",
        ": f local cell a a 100 ! ;",
        "#ignore signature : x {: -- cell :} ; : y {: -- cell :} ;",
        ": f {: -- cell :} 1 if 12 else local cell a a then ;",
        ": f local cell a begin 0 let b again b ;",
    ],
)
def test_invalid(src):
    with pytest.raises(_TranslateError, match=r"<input>:2:"):
        translate(LANG + src)


def test_mixed(tmp_path):
    (tmp_path / "old.fth").write_text(": inc 1+ ;", encoding="utf-8")
    (tmp_path / "new.fth").write_text(
        LANG + '#include "old.fth"\n: f {: cell n -- cell :} n old.inc ;',
        encoding="utf-8",
    )
    assert interpret('#include "new.fth"\n8 new.f', tmp_path / "main.fth").stack == [9]
    (tmp_path / "old.fth").write_text(": inc 2 let y ;", encoding="utf-8")
    with pytest.raises(_TranslateError):
        translate(LANG + '#include "old.fth"', source_path=tmp_path / "main.fth")


@pytest.mark.parametrize(
    "s", ["", "a", "abcd", "Hello", "12345678", "a  b ", "Привет", "x🚀я"]
)
def test_bytes(s):
    src = f"static_string m '{s}' m @ ."
    with warnings.catch_warnings(record=True) as messages:
        warnings.simplefilter("always")
        vm = run(src)
        binary = to_bytes(translate(LANG + src))
    data = s.encode() + b"\0"
    assert vm.output == data[:-1]
    assert binary.endswith(data + b"\0" * (-len(data) % 4))
    assert bool(messages) == (not s.isascii())


def test_strings():
    assert run(r".b' a\'b\n  c'").output == b"a'b\n  c"
    assert run('static_string m "abc" m @ . S" hi" . ." !"').output == b"abchi!"
    assert to_bytes(translate('static_string m "abc"')).endswith(
        struct.pack(">4I", 97, 98, 99, 0)
    )
    with pytest.warns(UserWarning, match="UTF-8"):
        assert run(".b' Привет'").output == "Привет".encode()
    with pytest.warns(UserWarning, match="бит"):
        assert run("511 as byte").stack == [255]


def test_isa():
    code = translate(LANG + ": f 10 let a a ; f", include_runtime=False)
    assert to_bytes(from_bytes(to_bytes(code))) == to_bytes(code)
    assert "LADJ -1" in to_hex(code)
    assert [i["opcode"] for i in code].count(Opcode.LDL) == 1
    assert to_bytes(translate(": f 1+ ; 2 f")) == to_bytes(
        translate(LANG + ": f 1+ ; 2 f")
    )


def test_old_sources():
    for path in [
        *(ROOT / "programs").glob("*.fth"),
        ROOT / "os/main.fth",
        ROOT / "os/boot.fth",
    ]:
        if not path.stem.startswith("forth2"):
            assert to_bytes(
                translate(path.read_text(encoding="utf-8"), source_path=path)
            )


def test_data_codec():
    code = translate(LANG + ".b' Hello'")
    binary = to_bytes(code)
    assert binary[-8:] == b"Hello\0\0\0"
    assert to_bytes(from_bytes(binary, data_offset=len(binary) - 8)) == binary
    assert "48656C6C - DATA" in to_hex(code)


def test_scoped_name():
    assert run(": f 1 let n 1 if 20 let n n else n then n ; f").stack == [20, 1]


def test_legacy_strings():
    old = 'static_string s "sample" s @ drop ." test"'
    assert to_bytes(translate(old)) == to_bytes(translate(LANG + old))


def test_mixed_text():
    with pytest.warns(UserWarning, match="UTF-8"):
        assert run("""." Яé" .b' Юé'""").output == "ЯéЮé".encode()
