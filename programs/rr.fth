#include "../os/trap.fth"

#define ARG_PTR   0x40000
#define IMAGE_END 20480
#define STEP      10

: worker ( -- )
    \ Получает PID и увеличивает счётчик между переключениями.
    \ Пример: ' worker

    ARG_PTR assign syscall.SysCallArgs args

    constants.SYSCALL_GETPID args.syscall !
    args ecall ( args -- )

    args.result @ ( as counter )

    begin
        dup args.arg0 !

        constants.SYSCALL_YIELD args.syscall !
        args ecall ( args -- )

        STEP + ( as counter )
    again
;

: spawn ( name -- )
    \ Создаёт процесс и выделяет страницу для SysCallArgs.
    \ Пример: S" worker" spawn

    ' worker swap process.create ( as proc )

    dup 0= if
        ." CREATE FAIL" cr
        halt
    then

    ARG_PTR 2 >> ( as va )
    constants.PTE_USER_RW
    rot

    process.push_mapping ( as success )

    0= if
        ." MAP FAIL" cr
        halt
    then
;

variable turns

: rr_trap ( -- )
    \ Проверяет кооперативное переключение двух процессов.
    \ Пример: ' rr_trap mtvec csr!

    mcause csr@ constants.CAUSE_ECALL_USER <> if
        ." BAD TRAP" cr
        halt
    then

    trap.handle_ecall

    trap.request.syscall @ constants.SYSCALL_YIELD = if

        trap.caller_pid @ . 32 emit
        trap.request.arg0 @ . cr

        turns @ 1 and 1 +

        trap.caller_pid @ <> if
            ." BAD PID" cr
            halt
        then

        turns @ 1 >> 10 *
        trap.caller_pid @ +

        trap.request.arg0 @ <> if
            ." BAD SUM" cr
            halt
        then

        turns @ 1 + dup turns !

        6 = if
            ." PASS" cr
            halt
        then
    then

    sched.prepare_return
    mret
;

variable turns

: rr_trap ( -- )
    \ Проверяет кооперативное переключение двух процессов.
    \ Пример: ' rr_trap mtvec csr!
    mcause csr@ constants.CAUSE_ECALL_USER <> if
        ." BAD TRAP" cr
        halt
    then

    trap.handle_ecall

    trap.request.syscall @ constants.SYSCALL_YIELD = if

        trap.caller_pid @ . 32 emit
        trap.request.arg0 @ . cr

        turns @ 1 and 1 +

        trap.caller_pid @ <> if
            ." BAD PID" cr
            halt
        then

        turns @ 1 >> 10 *
        trap.caller_pid @ +

        trap.request.arg0 @ <> if
            ." BAD SUM" cr
            halt
        then

        turns @ 1 + dup turns !

        6 = if
            ." PASS" cr
            halt
        then
    then

    sched.prepare_return
    mret
;

\ Инициализация ядра

trap.init
0 turns !
' rr_trap mtvec csr!
20480 vm.init_image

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
