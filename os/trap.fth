#include "vm.fth"
#include "timer.fth"

variable ticks \ Число обработанных прерываний таймера.
variable calls \ Число обработанных вызовов ecall.

: handle_timer ( -- )
    \ Увеличивает счётчик тиков и назначает следующий срок прерывания.
    \ Пример: trap.handle_timer
    ticks @ 1 + ticks !
    timer.rearm
;

: handle_ecall ( -- )
    \ Учитывает ecall и сдвигает mepc на одно слово за инструкцию вызова.
    \ Пример: trap.handle_ecall
    calls @ 1 + calls !
    mepc csr@ 1 + mepc csr!
;

: handle_illegal_instruction ( -- )
    \ Печатает адрес недопустимой инструкции и останавливает процессор.
    \ Пример: trap.handle_illegal_instruction
    ." illegal pc="
    mepc csr@ . cr
    halt
;

: trap_handler ( -- )
    \ Обрабатывает таймер, ecall и ошибки страниц. Возвращается через mret или останавливает процессор при сбое.
    \ Пример: ' trap.trap_handler mtvec csr!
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
    \ Отключает таймер, сбрасывает счётчики и устанавливает вектор ловушек.
    \ Пример: trap.init
    timer.disable

    0 ticks !
    0 calls !

    ' trap_handler mtvec csr!
;
