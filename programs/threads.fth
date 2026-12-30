#include "../os/context.fth"

variable item

\ Поток 1
: producer ( -- )
    \ Производит последовательность натуральных чисел.
    \ Пример: producer
    0

    begin
        1 +
        dup item !
        1 ecall
    again
;

\ Поток 2
: consumer ( -- )
    \ Накапливает сумму полученных чисел.
    \ Пример: consumer
    0

    begin
        item @ +
        1 ecall
    again
;

\ Управление контекстом
: resume ( id -- )
    \ Выбирает банк и устанавливает адрес продолжения.
    \ Пример: 2 resume
    dup context.select

    constants.CTX_PC context.read
    mepc csr!
;

: syscall_change_ctx ( -- )
    context.current 1 = if
        ." A: "
        item @ . cr
        2 resume
    else
        ." B: "
        2 constants.CTX_TOS context.read . cr
        item @ 4 = if
            2 constants.CTX_TOS context.read 10 = if
                ." PASS" cr
            else
                ." FAIL" cr
            then
            halt
        then
        1 resume
    then
;

\ Обработка прерываний
: handler ( -- )
    \ Переключает потоки после пользовательского ecall.
    \ Пример: ' handler mtvec csr!
    mcause csr@ 8 <> if
        ." TRAP "
        mcause csr@ . cr
        halt
    then

    context.current constants.CTX_TOS context.read

    dup 1 = if
        context.current context.drop_tos
        syscall_change_ctx
    then

    drop
    mret
;

\ Установка обработчика
' handler mtvec csr!

\ Установка начальных адресов потоков
' producer 1 constants.CTX_PC context.write
' consumer 2 constants.CTX_PC context.write

1 resume
mret
