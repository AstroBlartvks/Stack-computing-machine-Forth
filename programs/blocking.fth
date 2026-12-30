#include "../os/trap.fth"

#define ARG_PTR   0x40000
#define IMAGE_END 20480

: parent ( -- )
    \ Ждёт завершения дочернего процесса.
    \ Пример: ' parent
    ARG_PTR assign syscall.SysCallArgs args

    constants.SYSCALL_WAIT args.syscall !

    args.arg1 2 << args.arg0 !

    args ecall ( args -- )

    args.result @ 2 =
    args.arg1 @ 42 = and

    if
        0
    else
        1
    then

    args.arg0 !

    constants.SYSCALL_EXIT args.syscall !
    args ecall ( args -- )
;

: child ( -- )
    \ Спит три тика и завершается с кодом 42.
    \ Пример: ' child
    ARG_PTR assign syscall.SysCallArgs args

    3 args.arg0 !

    constants.SYSCALL_SLEEP args.syscall !
    args ecall ( args -- )

    args.result @ 0= if
        42
    else
        1
    then

    args.arg0 !

    constants.SYSCALL_EXIT args.syscall !
    args ecall ( args -- )
;

: spawn ( entry name -- proc )
    \ Создаёт процесс и отображает страницу аргументов.
    \ Пример: ' child S" child" spawn
    process.create

    dup 0= if
        halt
    then

    assign process.Proc p

    ARG_PTR 2 >>
    constants.PTE_USER_RW
    p process.push_mapping

    0= if
        halt
    then

    p
;

: test_irq ( -- )
    \ Проверяет успешное завершение родителя.
    \ Пример: ' test_irq mtvec csr!
    trap.dispatch

    mcause csr@ constants.CAUSE_ECALL_USER = if

        trap.request.syscall @ constants.SYSCALL_EXIT =
        trap.caller_pid @ 1 = and

        if
            trap.request.arg0 @ 0=
            runq.rq.clock @ 3 >= and

            if
                ." PASS"
            else
                ." FAIL"
            then

            cr halt
        then
    then

    sched.wait_ready
    sched.prepare_return
    mret
;

\ Инициализация

trap.init
IMAGE_END vm.init_image

context.init
process.init
sched.init

\ Создание родителя и ребёнка

' parent S" parent" spawn
' child S" child" spawn

2dup process.Proc.parent !
swap process.Proc.pid @ swap process.Proc.ppid !

\ Запуск

' test_irq mtvec csr!

sched.schedule
270000 sched.start_rr
sched.prepare_return

mret
