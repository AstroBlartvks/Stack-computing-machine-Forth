\ Обрабатывает прерывания таймера, системные вызовы и исключения процессора.
\ До разрешения прерываний вызовите trap.init, затем настройте интервал таймера.
\ После ecall выполнение продолжается со следующей команды. После выделения страницы
\ процессор повторяет команду, которая вызвала ошибку доступа.

#include "vm.fth"
#include "timer.fth"
#include "drivers/dma.fth"
#include "sched.fth"
#include "user/lib/syscall.fth"

variable ticks \ Число прерываний таймера после trap.init. Счётчик растёт на единицу за вызов обработчика.
variable calls \ Счётчик ecall из пользовательского и машинного режимов. trap.init обнуляет его вместе со счётчиком тиков.

syscall.SysCallArgs request

variable user_va
variable caller_pid
variable caller_root

: handle_timer ( -- )
    \ Учитывает тик и при необходимости переключает процесс.
    \ Пример: trap.handle_timer
    ticks @ 1 + ticks !

    sched.poll_uart
    sched.scheduler_tick

    sched.need_resched if
        sched.schedule
    then

    sched.arm
;

: handle_ecall ( -- )
    \ Обрабатывает системный вызов и при необходимости блокирует процесс.
    \ Пример: trap.handle_ecall
    calls @ 1 + calls !
    context.current constants.CTX_DSP context.read

    0= if
        halt
    then

    context.current constants.CTX_TOS context.read ( as args_ptr )

    dup 3 and if
        ." BAD PTR" cr
        halt
    then

    2 >> user_va !

    process.getpid caller_pid !
    process.current process.proc_pagetable
    dup caller_root !

    user_va @ ( as va )
    request 2 >> (as ka)
    syscall.SysCallArgs.size
    2 >> ( as count )

    vm.copy_from_user
    0= if
        ." BAD READ" cr
        halt
    then

    request syscall.syscall_handler

    syscall.restart @ if
        context.current constants.CTX_PC context.read
        1 -
        context.current constants.CTX_PC context.write

    else
        context.current context.drop_tos
        caller_root @

        user_va @
        syscall.SysCallArgs.result.offset 2 >> +

        request.result
        1

        vm.copy_to_user 0= if
            ." BAD WRITE" cr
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

: dispatch ( -- )
    \ Выбирает обработчик таймера, DMA или системного вызова.
    \ Пример: trap.dispatch
    mcause csr@

    dup constants.CAUSE_DMA = if
        drop
        dma.handle_irq
        exit
    then

    dup constants.CAUSE_TIMER = if
        drop
        handle_timer
        exit
    then

    dup constants.CAUSE_ECALL_USER = if
        drop
        handle_ecall
        exit
    then

    ." BAD CAUSE " . cr
    halt
;

: trap_handler ( -- )
    \ Обрабатывает прерывания и исключения процессора.
    \ Пример: ' trap.trap_handler mtvec csr!
    mcause csr@

    dup constants.CAUSE_TIMER =
    over constants.CAUSE_ECALL_USER = or
    over constants.CAUSE_DMA = or

    if
        drop
        dispatch
        sched.wait_ready
        sched.prepare_return

        mret
    then

    dup constants.CAUSE_ILLEGAL = if
        drop
        handle_illegal_instruction
    then

    dup constants.CAUSE_INST_PAGE_FAULT =
    over constants.CAUSE_LOAD_PAGE_FAULT = or
    over constants.CAUSE_STORE_PAGE_FAULT = or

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
    0 caller_pid !

    ' trap_handler mtvec csr!
;
