#include "../os/trap.fth"

\ : handle_timer ( -- )
\     ticks @ 1 + ticks !

\     timer.rearm

\     ticks @ 3 = if
\         timer.disable

\         ticks @ . cr
\         calls @ . cr

\         halt
\     then
\ ;

: user ( -- )
    ecall

    begin
    again
;


vm.init
trap.init

0 ptbr csr!

' user mepc csr!

5000 timer.set_interval
timer.enable

mret

halt
