#include "../os/trap.fth"

#define ARG_VA 0x10000

: worker ( -- )
    \ Получает PID и увеличивает счётчик между переключениями.
    \ Пример: ' worker

    constants.SYSCALL_GETPID ARG_VA !

    ARG_VA 2 << ecall

    ARG_VA 7 + @

    begin
        dup ARG_VA 1 + !

        constants.SYSCALL_YIELD ARG_VA !

        ARG_VA 2 << ecall

        10 +
    again
;

: spawn ( name -- )
    \ Создаёт процесс и выделяет страницу для SysCallArgs.
    \ Пример: S" worker" spawn

    ' worker swap
    process.create

    dup 0= if
        ." CREATE FAIL" cr
        halt
    then

    ARG_VA constants.PTE_USER_RW rot
    process.push_mapping

    0= if
        ." MAP FAIL" cr
        halt
    then
;

\ Инициализация ядра

trap.init
14336 vm.init_image

context.init
process.init
sched.init

\ Создание процессов

S" A" spawn
S" B" spawn

\ Запуск планировщика

sched.schedule
sched.prepare_return

mret
