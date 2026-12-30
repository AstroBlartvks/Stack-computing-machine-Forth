#include "vm.fth"
#include "trap.fth"
#include "timer.fth"

: init ( -- )
    \ Готовит обработчики и память, затем включает таймер с интервалом 270000 тактов.
    \ Пример: main.init
    trap.init
    14336 vm.init_image
    context.init
    process.init
    sched.init

    270000 timer.set_interval
    timer.enable
;

: main ( -- )
    \ Не реализовано. Служит точкой входа ОС после инициализации ядра.
    \ Пример: main.main
;

init
main
halt
