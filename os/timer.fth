#include "constants.fth"

variable period


: get_time ( -- lo hi )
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
    constants.MTIMECMP_HI !
    constants.MTIMECMP_LO !
;


: add_ticks ( lo hi delta -- lo2 hi2 )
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
    get_time
    period @ add_ticks
    set_timer
;


: set_interval ( ticks -- )
    dup 0= if halt then

    period !
    rearm
;


: enable ( -- )
    mstatus csr@
    10 or
    mstatus csr!
;


: disable ( -- )
    mstatus csr@
    8 invert and
    mstatus csr!
;
