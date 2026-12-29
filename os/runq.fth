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
    \ Сбрасывает все ячейки очереди при старте ядра.
    \ Пример: runq.init
    rq 2 >> dup RunQueue.size 2 >> +
    begin 2dup < while
        1 - 0 over !
    repeat drop drop
;
