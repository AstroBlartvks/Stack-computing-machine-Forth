#include "vm.fth"
#include "timer.fth"

variable ticks
variable calls


: handle_timer ( -- )
    ticks @ 1 + ticks !
    timer.rearm
;

: handle_ecall ( -- )
    calls @ 1 + calls !
    mepc csr@ 1 + mepc csr!
;


: handle_illegal_instruction ( -- )
    ." illegal pc="
    mepc csr@ . cr
    halt
;


: trap_handler ( -- )
    mcause csr@

    dup 7 = if
        drop
        handle_timer
        mret
    then

    dup 8 = over 11 = or if
        drop
        handle_ecall
        mret
    then

    dup 2 = if
        drop
        handle_illegal_instruction
    then

    dup 12 =
    over 13 = or
    over 15 = or
    if
        drop
        vm.handle_page_fault
        mret
    then

    ." cause=" . cr
    halt
;


: init ( -- )
    timer.disable

    0 ticks !
    0 calls !

    ' trap_handler mtvec csr!
;