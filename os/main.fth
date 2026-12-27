#include "vm.fth"
#include "trap.fth"
#include "timer.fth"

: init ( -- )
    trap.init
    vm.init

    270000 timer.set_interval
    timer.enable
;

: main ( -- )

;

init
main
halt
