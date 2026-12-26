"""Run from the repository root with python check_assign.py."""
from compiler.translator import translate
from compiler.forth_syntax import _TranslateError
from compiler.isa import to_bytes

header = "struct PgTBL cell addr cell level endstruct PgTBL first PgTBL second "
def binary(src):
    return to_bytes(translate(header + src))

pairs = [
    (": get swap assign PgTBL pgtbl pgtbl.addr cell@ + @ ; first 5 get halt",
     ": get swap >r r@ cell@ + @ r> drop ; first 5 get halt"),
    (": f assign PgTBL p p.level cell@ ; first f halt",
     ": f >r r@ 4 + cell@ r> drop ; first f halt"),
    (": f assign PgTBL p p ; first f halt",
     ": f >r r@ r> drop ; first f halt"),
    (": f assign PgTBL p p.level cell@ if p exit then 0 ; first f halt",
     ": f >r r@ 4 + cell@ if r@ r> drop exit then 0 r> drop ; first f halt"),
    (": g assign PgTBL p p.addr cell@ ; : f assign PgTBL p second g p.level cell@ + ; first f halt",
     ": g >r r@ cell@ r> drop ; : f >r second g r@ 4 + cell@ + r> drop ; first f halt"),
    (": f assign PgTBL p 42 p.level cell! ; first f halt",
     ": f >r 42 r@ 4 + cell! r> drop ; first f halt"),
]
for src, ref in pairs:
    assert binary(src) == binary(ref), src
bad = ["first assign PgTBL p", ": f assign Bad p ;", ": f assign PgTBL p p.missing ;",
       ": f if assign PgTBL p then ;", ": f begin assign PgTBL p until ;",
       ": f assign PgTBL p assign PgTBL q ;", ": f assign PgTBL p r@ ;",
       ": f >r assign PgTBL p ;", ": f assign PgTBL p ; : g p.addr ;"]
for src in bad:
    try:
        binary(src)
    except _TranslateError:
        continue
    raise AssertionError(src)
print(f"PASS: {len(pairs)} bytecode comparisons, {len(bad)} invalid programs rejected")

for src, ref in [
    ('first.addr @', 'first 2 >> @'),
    ('first.level @', 'first 2 >> 1 + @'),
    ('first PgTBL.level @', 'first 2 >> 1 + @'),
    ('PgTBL.level.offset', '4'),
    (': f assign PgTBL p p.level ! ; 3 first f', ': f >r r@ 2 >> 1 + ! r> drop ; 3 first f'),
    (': f assign PgTBL p p.addr @ ; first f', ': f >r r@ 2 >> @ r> drop ; first f'),
]:
    if src.startswith('first.'):
        assert binary(src + ' halt')
        continue
    assert binary(src+' halt') == binary(ref+' halt'), src
