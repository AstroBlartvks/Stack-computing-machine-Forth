#include "process.fth"

#define SCHED_NORMAL 0 \ Обычный режим планирования.
#define SCHED_FIFO   1 \ Обслуживание в порядке поступления.
#define SCHED_RR     2 \ Циклическая выдача квантов времени.
#define SCHED_IDLE   3 \ Режим фоновой задачи простоя.

#define DEFAULT_SLICE 10 \ Начальная длительность кванта в тиках.
#define DEFAULT_PRIO  120 \ Исходный приоритет задачи.

struct RunQueue
    \ Хранит очередь готовых процессов и статистику планировщика.
    cell head \ Первый процесс очереди
    cell tail \ Последний процесс очереди

    cell curr \ Выполняемый процесс
    cell idle \ Процесс простоя

    cell nr_running \ Число готовых задач
    cell nr_switches \ Число переключений контекста

    cell clock \ Время очереди
    cell min_vruntime \ Нижняя граница виртуального времени задач

    cell need_resched \ Запрос на повторный выбор задачи
endstruct

RunQueue rq \ Очередь готовых задач планировщика.

: init ( -- )
    \ Готовит очередь выполнения и счётчики планировщика.
    \ Пример: sched.init
    9
    begin
        1 - dup 0
        >
    while
        dup 2 << rq + 0 swap !
    repeat
    drop
    SCHED_IDLE rq.idle !
;

\ Работа с очередью

: enqueue_task ( proc -- )
    \ Добавляет процесс в очередь готовых задач.
    \ Пример: proc_a sched.enqueue_task
    assign process.Proc proc
    rq.tail @
    dup 0 = if
        rq.head proc !
        rq.tail proc !
    then
    assign process.Proc tail_proc
    tail_proc.run_next proc !
;

: dequeue_task ( proc -- )
    \ Не реализовано. Удаляет процесс из очереди готовых задач.
    \ Пример: proc_a sched.dequeue_task
;

: requeue_task ( proc -- )
    \ Не реализовано. Меняет положение процесса в очереди готовых задач.
    \ Пример: proc_a sched.requeue_task
;

: pick_next_task ( -- proc )
    \ Не реализовано. Выбирает процесс для следующего запуска.
    \ Пример: sched.pick_next_task
;

\ Планирование

: schedule ( -- )
    \ Не реализовано. Выбирает следующую задачу и передаёт ей управление.
    \ Пример: sched.schedule
;

: scheduler_tick ( -- )
    \ Не реализовано. Учитывает тик таймера и проверяет остаток кванта.
    \ Пример: sched.scheduler_tick
;

: context_switch ( prev next -- success )
    \ Не реализовано. Переключает контексты предыдущего и следующего процессов и возвращает признак успеха.
    \ Пример: prev_proc next_proc sched.context_switch
;

: switch_to ( next -- success )
    \ Не реализовано. Передаёт управление указанному процессу и возвращает признак успеха.
    \ Пример: next_proc sched.switch_to
;

: yield ( -- )
    \ Не реализовано. Позволяет текущей задаче добровольно уступить процессор.
    \ Пример: sched.yield
;

: idle ( -- )
    \ Не реализовано. Обслуживает простой процессора в ожидании готовых задач.
    \ Пример: sched.idle
;

\ Блокировка и пробуждение

: sleep ( chan -- )
    \ Не реализовано. Блокирует текущую задачу до события на канале ожидания.
    \ Пример: chan sched.sleep
;

: wakeup ( chan -- )
    \ Не реализовано. Пробуждает задачи, ожидающие события на канале.
    \ Пример: chan sched.wakeup
;

: wake_up_process ( proc -- )
    \ Не реализовано. Переводит указанный процесс из ожидания в очередь готовых задач.
    \ Пример: proc_a sched.wake_up_process
;

: sleep_ticks ( ticks -- )
    \ Не реализовано. Приостанавливает задачу на заданное число тиков.
    \ Пример: 5 sched.sleep_ticks
;

: check_sleepers ( -- )
    \ Не реализовано. Ищет задачи, для которых наступил срок пробуждения.
    \ Пример: sched.check_sleepers
;

\ Управление приоритетами

: set_priority ( priority proc -- )
    \ Не реализовано. Устанавливает приоритет процесса.
    \ Пример: sched.DEFAULT_PRIO proc_a sched.set_priority
;

: get_priority ( proc -- priority )
    \ Не реализовано. Возвращает приоритет процесса.
    \ Пример: proc_a sched.get_priority
;

: set_nice ( nice proc -- )
    \ Не реализовано. Задаёт поправку nice к приоритету процесса.
    \ Пример: 0 proc_a sched.set_nice
;

\ Управление вытеснением

: resched ( -- )
    \ Не реализовано. Запрашивает повторный выбор задачи.
    \ Пример: sched.resched
;

: need_resched ( -- flag )
    \ Не реализовано. Проверяет наличие запроса на перепланирование.
    \ Пример: sched.need_resched
;

: preempt_disable ( -- )
    \ Не реализовано. Запрещает вытеснение текущей задачи.
    \ Пример: sched.preempt_disable
;

: preempt_enable ( -- )
    \ Не реализовано. Снимает один уровень запрета вытеснения.
    \ Пример: sched.preempt_enable
;

\ Статистика

: update_curr ( -- )
    \ Не реализовано. Обновляет учёт времени текущей задачи.
    \ Пример: sched.update_curr
;

: nr_running ( -- count )
    \ Не реализовано. Возвращает число задач, готовых к выполнению.
    \ Пример: sched.nr_running
;

: nr_switches ( -- count )
    \ Не реализовано. Возвращает число переключений контекста.
    \ Пример: sched.nr_switches
;
