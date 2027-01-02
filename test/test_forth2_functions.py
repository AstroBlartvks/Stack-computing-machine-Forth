from pathlib import Path

import pytest

from compiler.forth_syntax import _TranslateError
from compiler.interpreter import interpret
from compiler.isa import Opcode as O, from_bytes, to_bytes, to_hex
from compiler.translator import translate

pytestmark = pytest.mark.filterwarnings("ignore::UserWarning")
LANG = "#lang FORTH2\n"
ADD = ": add {: cell cell -- cell :} + ; "
OP = "typedef fn {: cell cell -- cell :} Op " + ADD
APPLY = ": apply {: cell x cell y Op f -- cell :} x y f execute ; "


def test_dsp_call():
    old = translate(": add ( a b -- sum ) + ; 2 3 add", include_runtime=False)
    new = translate(LANG + ADD + "2 3 add", include_runtime=False)
    assert old == new
    assert [i["opcode"] for i in new[1:3]] == [O.ADD, O.RET]


@pytest.mark.parametrize("body", [
    "10 20 ' add execute",
    APPLY + "10 20 ' add apply",
    ": fetch {: -- Op :} ' add ; 10 20 fetch execute",
    ": test {: -- cell :} ' add let f 10 20 f execute ; test",
    ": test {: -- cell :} local Op f ' add f ! 10 20 f @ execute ; test",
    ": call {: cell cell Op -- cell :} execute ; 10 20 ' add call",
    "10 20 ' add as Op execute",
])
def test_execute(body):
    vm = interpret(LANG + OP + body)
    assert vm.stack == [30] and vm.lsp == 256 and not vm.r


@pytest.mark.parametrize("body", [
    ": bad {: cell -- cell :} ' add execute ;",
    ": bad {: cell cell -- :} ' add execute ;",
    "typedef fn {: half cell -- cell :} Fn ' add as Fn",
    ": neg {: cell -- cell :} negate ; " + APPLY + "1 2 ' neg apply",
    "typedef fn {: -- cell :} Fn Fn f ' add f !",
    "byte b b sload8", "byte b 1 b sstore8",
    ": bad local byte b b load8 ;", ": bad local byte b 3 b store8 ;",
])
def test_reject(body):
    with pytest.raises(_TranslateError):
        translate(LANG + OP + body)


def test_vfs():
    path = Path(__file__).resolve().parents[1] / "programs/vfs_demo.fth"
    assert interpret(path.read_text(encoding="utf-8"), path).stack == [1, 65]


def test_legacy():
    code = ": add ( a b -- sum ) + ; 10 20 ' add execute ( a b -- sum )"
    for prefix in ("", LANG):
        assert interpret(prefix + code).stack == [30]


@pytest.mark.parametrize("prefix,base", [("", 12000), ("", 17408), ("s", 1020)])
def test_lanes(prefix, base):
    body = "55 sp! ladj -1 "
    for i in range(4):
        body += f"{0x180+i} {base+i} {prefix}store8 "
    for i in range(4):
        body += f"{base+i} {prefix}load8 "
    for i in [0, 2]:
        body += f"{base+i} {prefix}load16 {0x1abcd+i} {base+i} {prefix}store16 "
    body += ("ldl 0 " if prefix else f"{base//4} @ ") + "ladj 1 sp@"
    assert interpret(LANG + body).stack == [128,129,130,131,0x8081,0x8283,0xabcdabcf,55]
    code = translate(LANG + body, include_runtime=False)
    assert to_bytes(from_bytes(to_bytes(code))) == to_bytes(code)
    assert to_hex(code)


@pytest.mark.parametrize("body", ["3 load16", "2 1 store16", "1024 sload8", "4 1023 sstore16"])
def test_faults(body):
    with pytest.raises(IndexError):
        interpret(LANG + body)


def test_typed_access():
    code = LANG + """byte b half h
    : test local byte x local half y
      7 b ! b @ x ! 500 h ! h @ y ! x @ y @ ;
    test 3 b store8 b load8"""
    assert interpret(code).stack == [7,500,3]
    assert {O.LOAD8,O.LOAD16,O.SLOAD8,O.SLOAD16,O.STORE8,O.STORE16,O.SSTORE8,O.SSTORE16} <= {
        i["opcode"] for i in translate(code, include_runtime=False)
    }


@pytest.mark.parametrize("prefix", ["", LANG])
def test_old_names(prefix):
    assert interpret(prefix + ": load8 ( -- n ) 88 ; : store16 ( -- n ) 16 ; load8 store16 +").stack == [104]
