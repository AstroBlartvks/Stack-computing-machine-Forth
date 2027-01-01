#lang FORTH2

struct Cpu
    \ Описание: Состояние процессора и планировщика.
    \ Пример: Cpu current_cpu

    cell id
    \ Описание: Идентификатор процессора.
    \ Пример: current_cpu.id @

    ptr<Proc> curr
    \ Описание: Текущий процесс.
    \ Пример: current_cpu.curr @

    ptr<Context> scheduler_ctx
    \ Описание: Контекст планировщика.
    \ Пример: current_cpu.scheduler_ctx @

    ptr<RunQueue> runqueue
    \ Описание: Очередь готовых процессов.
    \ Пример: current_cpu.runqueue @

    cell preempt_count
    \ Описание: Глубина запрета вытеснения.
    \ Пример: current_cpu.preempt_count @

    cell irq_depth
    \ Описание: Глубина вложенных прерываний.
    \ Пример: current_cpu.irq_depth @

    cell ticks
    \ Описание: Число тиков процессора.
    \ Пример: current_cpu.ticks @

    bool online
    \ Описание: Готовность процессора к работе.
    \ Пример: current_cpu.online @
endstruct

Cpu current_cpu

: cpuid {: -- cell :}
    \ Описание: Возвращает идентификатор процессора.
    \ Пример: cpuid .
    current_cpu.id @
;

: mycpu {: -- ptr<Cpu> :}
    \ Описание: Возвращает адрес описания процессора.
    \ Пример: mycpu let cpu
    current_cpu
;

: myproc {: -- ptr<Proc> :}
    \ Описание: Возвращает указатель на текущий процесс.
    \ Пример: myproc let proc
    current_cpu.curr @
;
