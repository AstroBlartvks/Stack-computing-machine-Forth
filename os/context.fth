#include "constants.fth"

#define CTX_NONE 0xFFFFFFFF

struct Context
    cell id
    cell owner
    cell saved
    cell buffer
    cell last_used
endstruct


: init ( -- )
;

: current ( -- id )
;

: select ( id -- )
;

: read ( id reg -- value )
;

: write ( value id reg -- )
;

: clear ( id -- )
;

: alloc ( -- id )
;

: release ( id -- )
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