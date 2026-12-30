\ Обрабатывает прерывания таймера, системные вызовы и исключения процессора.
\ До разрешения прерываний вызовите trap.init, затем настройте интервал таймера.
\ После ecall выполнение продолжается со следующей команды. После выделения страницы
\ процессор повторяет команду, которая вызвала ошибку доступа.

#include "vm.fth"
#include "timer.fth"
#include "sched.fth"
#include "user/lib/syscall.fth"

variable ticks \ Число прерываний таймера после trap.init. Счётчик растёт на единицу за вызов обработчика.
variable calls \ Счётчик ecall из пользовательского и машинного режимов. trap.init обнуляет его вместе со счётчиком тиков.

syscall.SysCallArgs request

variable user_va
variable turns

: handle_timer ( -- )
    \ Увеличивает ticks на единицу и через timer.rearm назначает следующий тик от текущего времени.
    \ Пример: trap.handle_timer
    ticks @ 1 + ticks !
    timer.rearm

    sched.scheduler_tick

    sched.need_resched
    if
        sched.schedule
    then
;

: handle_ecall ( -- )
    \ Принимает структуру системного вызова из пользовательской памяти.
    \ Пример: handle_ecall
    calls @ 1 + calls !

    context.current constants.CTX_DSP context.read
    0= if halt then

    context.current constants.CTX_TOS context.read

    dup 3 and if
        ." BAD PTR" cr
        halt
    then

    2 >> user_va !

    process.current process.proc_pagetable
    user_va @
    request 2 >>
    syscall.SysCallArgs.size 2 >>

    vm.copy_from_user 0= if
        ." BAD READ" cr
        halt
    then

    context.current context.drop_tos
    request syscall.syscall_handler

    process.current process.proc_pagetable
    user_va @ 7 +
    request.result
    1

    vm.copy_to_user 0= if
        ." BAD WRITE" cr
        halt
    then

    request.syscall @ constants.SYSCALL_YIELD = if
        process.getpid . 32 emit
        request.arg0 @ . cr
        turns @ 1 and 1 +
        process.getpid <> if
            ." BAD PID" cr
            halt
        then

        turns @ 1 >> 10 *
        process.getpid +
        request.arg0 @ <> if
            ." BAD SUM" cr
            halt
        then

        turns @ 1 + dup turns !

        6 = if
            ." PASS" cr
            halt
        then
    then

    sched.need_resched if
        sched.schedule
    then
;

: handle_illegal_instruction ( -- )
    \ Печатает адрес недопустимой команды из mepc и останавливает процессор через halt.
    \ Пример: trap.handle_illegal_instruction
    ." illegal pc="
    mepc csr@ . cr
    halt
;

: trap_handler ( -- )
    \ Выбирает обработчик по mcause, если ecall, то вытаскивает  и возвращается через mret. Для неизвестной причины печатает код и останавливает процессор.
    \ Пример: ' trap.trap_handler mtvec csr!
    mcause csr@

    dup 7 = if
        drop
        handle_timer
        sched.prepare_return
        mret
    then

    dup 8 = if
        drop
        handle_ecall
        sched.prepare_return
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
    \ Запрещает прерывания таймера, обнуляет оба счётчика и записывает адрес обработчика в mtvec.
    \ Пример: trap.init
    timer.disable

    0 ticks !
    0 calls !
    0 turns !

    ' trap_handler mtvec csr!
;
