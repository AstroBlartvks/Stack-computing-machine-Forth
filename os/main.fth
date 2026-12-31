#include "vm.fth"
#include "trap.fth"
#include "timer.fth"
#include "drivers/sd.fth"

#include "user/lib/stdio.fth"

static_string welcome "Добропожаловать в ForthAstroOS"

: init ( -- )
    \ Инициализирует подсистемы ядра.
    \ Пример: init
    trap.init

    ." VM init" cr
    20480 vm.init_image

    ." Context init" cr
    context.init

    ." Process init" cr
    process.init

    ." Scheduler init" cr
    sched.init

    dma.init if ." DMA busy" cr halt then

    270000 timer.set_interval
    \ timer.enable
;

: main ( -- )
    \ Проверяет успешную загрузку ядра.
    \ Пример: main
    ." Kernel started!" cr

    ." Free pages: "
    vm.count_free_pages . cr

    welcome @ stdio.printf
;

init
main
halt
