struct Cpu
    \ Хранит состояние процессора и его планировщика.
    cell id \ Идентификатор процессора

    cell curr \ Текущий процесс
    cell scheduler_ctx \ Контекст планировщика
    cell runqueue \ Очередь готовых процессов

    cell preempt_count \ Глубина запрета вытеснения
    cell irq_depth \ Глубина вложенных прерываний

    cell ticks \ Число тиков процессора
    cell online \ Признак готовности к работе
endstruct

variable current_cpu

: cpuid ( -- id )
    \ Возвращает идентификатор текущего процессора.
    \ Пример: cpu.cpuid
    current_cpu assign Cpu cpu
    cpu.id @
;

: mycpu ( -- cpu )
    \ Возвращает указатель на описание текущего процессора.
    \ Пример: cpu.mycpu
    current_cpu
;

: myproc ( -- proc )
    \ Возвращает указатель на процесс, который выполняет процессор.
    \ Пример: cpu.myproc
    current_cpu assign Cpu cpu
    cpu.curr @
;
