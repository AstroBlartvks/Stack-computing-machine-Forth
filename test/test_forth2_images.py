from pathlib import Path
import subprocess
import sys

import pytest

from compiler.forth_syntax import _TranslateError
from compiler.interpreter import Machine, interpret
from compiler.isa import to_bytes
from compiler.translator import translate
from run import prepare_image, SDRAM_BASE, SDRAM_SIZE

ROOT = Path(__file__).resolve().parents[1]
LANG = "#lang FORTH2\n"


def test_point_storage():
    path = ROOT / "programs/points.fth"
    vm = interpret(path.read_text(), path)
    assert vm.stack == [30, 70] and vm.lsp == 256
    with pytest.raises(_TranslateError, match="покидает"):
        translate(LANG + ": bad {: -- stackptr<cell> :} local cell a a ;")


def test_borrowed():
    src = """
    : id {: stackptr<cell> p -- stackptr<cell> :} p ;
    : forward {: stackptr<cell> p -- stackptr<cell> :} p id ;
    : ok local cell a 41 a ! a forward @ 1+ ;
    ok
    """
    assert interpret(LANG + src).stack == [42]
    with pytest.raises(_TranslateError, match="покидает"):
        translate(LANG + src.replace("a forward @ 1+", "a forward"))


def test_associate():
    path = ROOT / "programs/associate.fth"
    src = path.read_text()
    assert interpret(src).stack == [62]
    with pytest.raises(_TranslateError, match="сигнатура"):
        translate(src.replace("#ignore stack_associate", ""))
    with pytest.raises(_TranslateError, match="сигнатура"):
        translate(src + "\n: bad {: -- cell :} ;")


def test_actual_pointer_type():
    src = """
    cell value
    #ignore stack_associate
    : ref {: -- byte :} value ;
    111 ref ! ref @
    """
    assert interpret(LANG + src).stack == [111]


def test_no_phantom_outputs():
    src = "#ignore stack_associate : f {: cell x -- cell :} ; "
    assert interpret(LANG + src + "12 1 f 2 f").stack == [12]
    with pytest.raises(_TranslateError, match="Недостаточно"):
        translate(LANG + src + "1 f drop")
    with pytest.raises(_TranslateError, match="покидает"):
        translate(LANG + "#ignore stack_associate : f local cell a a ;")


def test_uncertain_exit():
    src = """
    #ignore stack_associate
    : f {: cell n -- :} n if 7 exit then 8 9 ;
    1 f 0 f
    """
    assert interpret(LANG + src).stack == [7, 8, 9]


@pytest.mark.parametrize("command", [["run.py"], ["-m", "compiler.translator"]])
def test_hxd(tmp_path, command):
    p = tmp_path / "demo.fth"
    p.write_text(LANG + "42 halt")
    subprocess.run([sys.executable, *command, str(p), "--hxd", "--org", "0x4000"],
                   check=True, cwd=ROOT)
    raw = p.with_suffix(".hxd").read_bytes()
    assert raw == bytes.fromhex("40001001 10000000 0000002a 01000000")
    assert bytes.fromhex(p.with_suffix(".hxd.txt").read_text()) == raw
    assert Machine(raw, SDRAM_BASE).run().stack == [42]


def test_direct(tmp_path):
    p = tmp_path / "program.fth"
    p.write_text("variable v 5000 allot : f 42 v ! v @ ; f halt")
    image, base, _ = prepare_image(p)
    assert base == SDRAM_BASE
    assert image == to_bytes(translate(p.read_text(), origin=base))
    assert Machine(image, base).run().stack == [42]
    p.write_text("42 halt")
    assert prepare_image(p)[1] == 0
    assert prepare_image(p, sdram=True)[1] == SDRAM_BASE
    with pytest.raises(ValueError):
        prepare_image(p, hardware=True, sdram=True)
    with pytest.raises(ValueError):
        prepare_image(p, boot=True, sdram=True)


def test_image_bounds(tmp_path):
    p = tmp_path / "test.bin"
    p.write_bytes(bytes(SDRAM_BASE))
    assert prepare_image(p)[1] == 0
    p.write_bytes(bytes(SDRAM_BASE+4))
    with pytest.raises(ValueError):
        prepare_image(p)
    assert prepare_image(p, sdram=True)[1] == SDRAM_BASE
    p.write_bytes(bytes(SDRAM_SIZE+4))
    with pytest.raises(ValueError):
        prepare_image(p, sdram=True)
