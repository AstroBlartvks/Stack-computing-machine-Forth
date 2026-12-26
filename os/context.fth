#include "constants.fth"

#define CTX_NONE 0xFFFFFFFF

struct Context
    cell id
    cell owner
    cell saved
    cell buffer
    cell last_used
endstruct

variable ctx_bitmap

: init ( -- )
    0x00000001 ctx_bitmap !
;

: current ( -- id )
    constants.MCTX @
;

: select ( id -- )
    constants.MCTX !
;

: read ( id reg -- value )
    swap constants.CTX_SHIFT << + constants.CTX_ADDR !
    constants.CTX_DATA @
;

: write ( value id reg -- )
    swap constants.CTX_SHIFT << + constants.CTX_ADDR ! constants.CTX_DATA !
;

: clear ( id -- )
    0
    begin dup 11 < while
        2dup 0 rot rot write
        1 +
    repeat
    drop drop
;

: alloc ( -- id-or-NONE )
    1
    begin
        dup constants.CTX_COUNT <
    while
        1 over << ctx_bitmap @ and 0=
        if
            1 over << ctx_bitmap @ or ctx_bitmap !
            exit
        then
        1 +
    repeat
    drop CTX_NONE
;

: release ( id -- )
    dup 0= over constants.CTX_COUNT >= or
    if drop exit then

    dup clear 1 swap << invert ctx_bitmap @ and ctx_bitmap !
;


\ Работа с аппаратными стеками

: dstack_read ( id index -- value )
;

: dstack_write ( value id index -- )
;

: rstack_read ( id index -- value )
;

: rstack_write ( value id index -- )
;


\ Сохранение и восстановление

: save ( id buffer -- success )
;

: restore ( buffer id -- success )
;

: save_regs ( id buffer -- )
;

: restore_regs ( buffer id -- )
;

: save_stacks ( id buffer -- )
;

: restore_stacks ( buffer id -- )
;


\ Управление резидентностью контекста

: load ( ctx -- success )
;

: unload ( ctx -- success )
;

: find_free ( -- id )
;

: find_victim ( -- id )
;

: switch_to ( prev_ctx next_ctx -- success )
;