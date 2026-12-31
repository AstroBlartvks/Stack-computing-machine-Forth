#include "process.fth"
#include "timer.fth"
#include "drivers/dma.fth"
#include "runq.fth"

#define SCHED_NORMAL 0 \ Обычный режим планирования.
#define SCHED_FIFO   1 \ Обслуживание в порядке поступления.
#define SCHED_RR     2 \ Циклическая выдача квантов времени.
#define SCHED_IDLE   3 \ Режим фоновой задачи простоя.

#define DEFAULT_SLICE 10 \ Начальная длительность кванта в тиках.
#define DEFAULT_PRIO  120 \ Исходный приоритет задачи.

variable depth
variable rr_active
variable deadline_lo

#define RX_CHANNEL -1
#define TX_CHANNEL -2

: init ( -- )
    \ Инициализирует планировщик и очередь процессов.
    \ Пример: sched.init
    0 depth !
    0 rr_active !

    runq.init
;

\ Работа с очередью

: enqueue_task ( proc -- )
    \ Добавляет процесс в очередь готовых задач.
    \ Пример: proc_a sched.enqueue_task
    process.enqueue
;

: dequeue_task ( proc -- )
    \ Удаляет процесс из очереди готовых задач.
    \ Пример: proc_a sched.dequeue_task
    process.dequeue
;

: requeue_task ( proc -- )
    \ Меняет положение процесса в очереди готовых задач.
    \ Пример: proc_a sched.requeue_task
    dup process.dequeue process.enqueue
;

: pick_next_task ( -- proc )
    \ Выбирает процесс для следующего запуска.
    \ Пример: sched.pick_next_task
    process.pick_ready
;

\ Управление приоритетами

: set_priority ( priority proc -- )
    \ Устанавливает приоритет процесса.
    \ Пример: sched.DEFAULT_PRIO proc_a sched.set_priority
    process.Proc.priority !
;

: get_priority ( proc -- priority )
    \ Возвращает приоритет процесса.
    \ Пример: proc_a sched.get_priority
    process.Proc.priority @
;

: set_nice ( nice proc -- )
    \ Задаёт поправку nice к приоритету процесса.
    \ Пример: 0 proc_a sched.set_nice
    process.Proc.nice !
;

\ Управление вытеснением

: resched ( -- )
    \ Запрашивает повторный выбор задачи.
    \ Пример: sched.resched
    1 runq.rq.need_resched !
;

: need_resched ( -- flag )
    \ Проверяет наличие запроса на перепланирование.
    \ Пример: sched.need_resched
    runq.rq.need_resched @
;

\ Статистика

: nr_running ( -- count )
    \ Возвращает число задач, готовых к выполнению.
    \ Пример: sched.nr_running
    runq.rq.nr_running @
;

: nr_switches ( -- count )
    \ Возвращает число переключений контекста.
    \ Пример: sched.nr_switches
    runq.rq.nr_switches @
;

: preempt_disable ( -- )
    \ Временно запрещает смену процесса.
    \ Пример: sched.preempt_disable
    depth @ 1 + depth !
;

: preempt_enable ( -- )
    \ Снимает один уровень запрета. Запрос проверяет schedule.
    \ Пример: sched.preempt_enable
    depth @ if depth @ 1 - depth ! then
;

: update_curr ( -- )
    \ Учитывает один пользовательский тик.
    \ Пример: sched.update_curr
    process.current dup 0= if drop exit then
    assign process.Proc p
    p.utime @ 1 + p.utime !
    p.vruntime @ 1 + p.vruntime !
    p.timeslice @ if p.timeslice @ 1 - p.timeslice ! then
    p.timeslice @ 0= if resched then
;

\ Блокировка и пробуждение

: wake_up_process ( proc -- )
    \ Переводит спящий процесс в очередь готовых.
    \ Пример: p sched.wake_up_process
    dup 0= if drop exit then
    assign process.Proc p
    p.state @ process.SLEEPING <> if exit then
    0 p.chan ! 0 p.wakeup_time !
    process.RUNNABLE p process.set_state
    process.current 0= if resched then
;

: wakeup ( chan -- )
    \ Будит процессы на указанном ненулевом канале.
    \ Пример: 12 sched.wakeup
    dup 0= if drop exit then
    process.proc_head @
    begin dup while
        2dup process.Proc.chan @ = if dup wake_up_process then
        process.Proc.next @
    repeat drop drop
;

: check_sleepers ( -- )
    \ Проверяет сроки пробуждения. Интервал меньше половины диапазона часов.
    \ Пример: sched.check_sleepers
    process.proc_head @
    begin dup while
        dup process.get_state process.SLEEPING =
        over process.Proc.chan @ 0= and if
            runq.rq.clock @ over process.Proc.wakeup_time @ - 0 >= if
                dup wake_up_process
            then
        then
        process.Proc.next @
    repeat drop
;

\ Планирование

: scheduler_tick ( -- )
    \ Учитывает тик и выставляет запрос смены задачи.
    \ Пример: sched.scheduler_tick
    runq.rq.clock @ 1 + runq.rq.clock !
    update_curr check_sleepers
;

: context_switch ( prev next -- success )
    \ Выбирает банк из ядра. При отказе очередь остаётся прежней.
    \ Пример: process.current p sched.context_switch
    over process.current <> over 0= or if drop drop 0 exit then
    assign process.Proc task
    task.state @ process.RUNNABLE <> if drop 0 exit then
    task.ctx @ context.switch_to 0= if drop 0 exit then
    dup if
        process.RUNNABLE swap process.set_state
    else drop then
    process.RUNNING task process.set_state
    task runq.rq.curr !
    DEFAULT_SLICE task.timeslice !
    task.switches @ 1 + task.switches !
    runq.rq.nr_switches @ 1 + runq.rq.nr_switches !
    0 runq.rq.need_resched !
    1
;

: switch_to ( next -- success )
    \ Выбирает готовую задачу, если вытеснение разрешено.
    \ Пример: p sched.switch_to
    depth @ if drop 0 exit then
    process.current swap context_switch
;

: idle ( -- )
    \ Отмечает отсутствие готовой задачи. Возврат в U запрещён до выбора процесса.
    \ Пример: sched.idle
    0 runq.rq.curr !
    resched
;

: schedule ( -- )
    \ Выбирает задачу по FIFO. Вызывать на границе возврата из ловушки.
    \ Пример: sched.schedule
    depth @ if resched exit then
    process.current dup if
        process.is_killed if -1 process.do_exit then
    else drop then
    pick_next_task dup if
        switch_to 0= if resched then
    else
        drop
        process.current dup if
            process.Proc.timeslice DEFAULT_SLICE swap !
            0 runq.rq.need_resched !
        else drop idle then
    then
;

: yield ( -- )
    \ Запрашивает добровольную смену задачи.
    \ Пример: sched.yield
    resched schedule
;

: sleep ( chan -- )
    \ Снимает текущую задачу с выполнения до сигнала на ненулевом канале.
    \ Пример: 12 sched.sleep
    dup 0= depth @ or process.current 0= or if drop exit then
    process.current assign process.Proc p
    p.chan ! 0 p.wakeup_time !
    process.SLEEPING p process.set_state
    idle
;

: sleep_ticks ( ticks -- )
    \ Откладывает задачу на положительное число тиков.
    \ Пример: 3 sched.sleep_ticks
    dup 0 <= depth @ or process.current 0= or if drop exit then
    process.current assign process.Proc p
    runq.rq.clock @ + p.wakeup_time !
    0 p.chan !
    process.SLEEPING p process.set_state
    idle
;

: arm ( -- )
    \ Устанавливает порог следующего прерывания таймера.
    \ Пример: sched.arm
    timer.get_time
    timer.period @ timer.add_ticks

    over deadline_lo !

    timer.set_timer
;

: prepare_return ( -- )
    \ Восстанавливает регистры выбранного процесса перед mret.
    \ Пример: sched.prepare_return

    process.current

    dup 0= if
        ." NO TASK" cr
        halt
    then

    process.Proc.ctx @
    context.Context.id @

    dup context.current <> if
        ." BAD BANK" cr
        halt
    then

    dup constants.CTX_PC context.read
    mepc csr!

    dup constants.CTX_PTBR context.read
    ptbr csr!

    dup constants.CTX_MSCRATCH context.read
    mscratch csr!

    constants.CTX_MSTATUS context.read
    constants.MSTATUS_MPP invert and

    rr_active @ if
        constants.MSTATUS_MIE or
        constants.MSTATUS_MTIE or
    then

    constants.MSTATUS_DMAIE invert and
    dma.irq_mask or
    mstatus csr!
;

: start_rr ( interval -- )
    \ Включает вытеснение и задаёт длительность тика в тактах.
    \ Пример: 270000 sched.start_rr
    dup 0 <= if
        drop halt
    then

    timer.period !
    1 rr_active !

    arm
;

: poll_uart ( -- )
    \ Будит процессы, ожидающие готовности UART.
    \ Пример: sched.poll_uart
    constants.IN_STATUS @ 1 and if
        RX_CHANNEL wakeup
    then

    constants.OUT_STATUS @ 1 and if
        TX_CHANNEL wakeup
    then
;

: wait_ready ( -- )
    \ Ожидает появления готового процесса.
    \ Пример: sched.wait_ready
    begin
        process.current 0=
    while
        poll_uart

        rr_active @ if
            constants.MTIME_LO @ deadline_lo @ - 0 >= if
                scheduler_tick
                arm
            then
        then

        pick_next_task if
            schedule

            process.current 0= if
                ." SWITCH FAIL" cr
                halt
            then
        then
    repeat
;
