#define SCHED_NORMAL  0
#define SCHED_FIFO    1
#define SCHED_RR      2
#define SCHED_IDLE    3

#define DEFAULT_SLICE 10
#define DEFAULT_PRIO  120

struct RunQueue
    cell head
    cell tail

    cell curr
    cell idle

    cell nr_running
    cell nr_switches

    cell clock
    cell min_vruntime

    cell need_resched
endstruct

RunQueue rq

: init ( -- )
;


\ Работа с очередью

: enqueue_task ( proc -- )
;

: dequeue_task ( proc -- )
;

: requeue_task ( proc -- )
;

: pick_next_task ( -- proc )
;


\ Планирование

: schedule ( -- )
;

: scheduler_tick ( -- )
;

: context_switch ( prev next -- success )
;

: switch_to ( next -- success )
;

: yield ( -- )
;

: idle ( -- )
;


\ Блокировка и пробуждение

: sleep ( chan -- )
;

: wakeup ( chan -- )
;

: wake_up_process ( proc -- )
;

: sleep_ticks ( ticks -- )
;

: check_sleepers ( -- )
;


\ Управление приоритетами

: set_priority ( priority proc -- )
;

: get_priority ( proc -- priority )
;

: set_nice ( nice proc -- )
;


\ Управление вытеснением

: resched ( -- )
;

: need_resched ( -- flag )
;

: preempt_disable ( -- )
;

: preempt_enable ( -- )
;


\ Статистика

: update_curr ( -- )
;

: nr_running ( -- count )
;

: nr_switches ( -- count )
;