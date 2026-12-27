#include "constants.fth"

\ Выдели swap 10 << + и выбери Rename над строкой. Введи addr.
: write ( value id reg -- )
    swap 10 << +
    constants.CTX_ADDR !
    constants.CTX_DATA !
;

\ Подпись результата сохраняется после dup и при переносе на R.
: demo ( id reg -- addr )
    swap 10 << +
    dup >r
    drop
    r>
;

struct PgTBL
    cell addr
    cell level
endstruct

PgTBL root

\ Попробуй F2 на pgtbl и отдельно на addr.
: get_addr ( ptr -- addr )
    assign PgTBL pgtbl
    pgtbl.addr @
;

: get_level ( ptr -- level )
    assign PgTBL pgtbl
    pgtbl.level @
;

root get_addr drop
halt
