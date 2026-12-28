\ Управляет 64-битным таймером через регистры MTIME и MTIMECMP в машинном режиме.
\ В паре lo hi младшие 32 бита лежат глубже, старшие находятся на вершине стека.
\ Сначала задайте интервал в тактах, затем разрешите прерывания. Обработчик
\ таймера вызывает timer.rearm, чтобы назначить следующее срабатывание.

#include "constants.fth"

variable period \ Интервал в тактах для timer.rearm. Слово timer.set_interval задаёт его перед первым срабатыванием.

: get_time ( -- lo hi )
    \ Читает 64-битный MTIME и оставляет hi на вершине стека. Если за время чтения изменилось hi, повторяет попытку.
    \ Пример: timer.get_time . . cr
    begin
        constants.MTIME_HI @
        constants.MTIME_LO @

        over constants.MTIME_HI @ =

        if
            swap exit
        then

        drop drop
    again
;

: set_timer ( lo hi -- )
    \ Задаёт абсолютный порог MTIMECMP. Запись hi готовит старшую половину, запись lo применяет обе половины сразу.
    \ Пример: lo hi timer.set_timer
    constants.MTIMECMP_HI !
    constants.MTIMECMP_LO !
;

: add_ticks ( lo hi delta -- lo2 hi2 )
    \ Прибавляет delta тактов к 64-битному времени. При переполнении младшего слова переносит единицу в старшее.
    \ Пример: 0xFFFFFFFF 0 1 timer.add_ticks . . cr
    swap >r

    over +

    dup 0x80000000 +
    rot 0x80000000 + <

    if
        r> 1 +
    else
        r>
    then
;

: rearm ( -- )
    \ Прибавляет сохранённый интервал к текущему MTIME. Задержка обработчика сдвигает следующее срабатывание.
    \ Пример: timer.rearm
    get_time
    period @ add_ticks
    set_timer
;

: set_interval ( ticks -- )
    \ Сохраняет интервал в тактах и сразу задаёт первый порог. При нуле останавливает процессор через halt.
    \ Пример: 270000 timer.set_interval
    dup 0= if halt then

    period !
    rearm
;

: enable ( -- )
    \ Разрешает прерывания таймера и устанавливает общий флаг прерываний в mstatus. Если порог уже достигнут, запрос активен.
    \ Пример: timer.enable
    mstatus csr@
    10 or
    mstatus csr!
;

: disable ( -- )
    \ Запрещает прерывания таймера в mstatus. Сохраняет порог и общий флаг прерываний. Счётчик продолжает идти.
    \ Пример: timer.disable
    mstatus csr@
    8 invert and
    mstatus csr!
;
