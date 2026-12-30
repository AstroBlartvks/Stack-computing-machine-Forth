#include "../os/trap.fth"

#define ARG_PTR   0x40000
#define IMAGE_END 14336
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

\ Инициализация ядра

trap.init
IMAGE_END vm.init_image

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
