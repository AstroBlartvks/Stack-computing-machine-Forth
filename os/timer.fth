#include "constants.fth"

variable period \ Интервал между установкой и срабатыванием таймера в тактах.

: get_time ( -- lo hi )
    \ Читает 64-битный счётчик тактов. Повторяет чтение при изменении старшей половины.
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
    \ Задаёт порог прерывания. Запись младшего слова фиксирует обе половины.
    \ Пример: lo hi timer.set_timer
    constants.MTIMECMP_HI !
    constants.MTIMECMP_LO !
;

: add_ticks ( lo hi delta -- lo2 hi2 )
    \ Прибавляет 32-битное число тактов к паре слов с переносом в старшую половину.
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
    \ Назначает прерывание через сохранённый интервал от текущего времени.
    \ Пример: timer.rearm
    get_time
    period @ add_ticks
    set_timer
;

: set_interval ( ticks -- )
    \ Сохраняет период в тактах и обновляет порог. При нулевом периоде останавливает процессор.
    \ Пример: 270000 timer.set_interval
    dup 0= if halt then

    period !
    rearm
;

: enable ( -- )
    \ Устанавливает в mstatus общий флаг прерываний и разрешает прерывания таймера.
    \ Пример: timer.enable
    mstatus csr@
    10 or
    mstatus csr!
;

: disable ( -- )
    \ Снимает разрешение таймера, сохраняя общий флаг прерываний.
    \ Пример: timer.disable
    mstatus csr@
    8 invert and
    mstatus csr!
;
