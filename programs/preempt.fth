#include "../os/trap.fth"

#define INTERVAL  50000
#define IMAGE_END 20480

: worker ( -- )
    \ Бесконечно увеличивает счётчик без yield.
    \ Пример: ' worker
    123 >r

    0
    begin
        1 +
    again
;

: test_irq ( -- )
    \ Проверяет порядок выполнения процессов и сохранность RStack.
    \ Пример: ' test_irq mtvec csr!
    mcause csr@ constants.CAUSE_TIMER <> if
        ." BAD CAUSE" cr
        halt
    then

    context.current constants.CTX_TORS context.read

    123 <> if
        ." BAD R" cr
        halt
    then

    trap.ticks @ sched.DEFAULT_SLICE /
    1 and 1 + ( as expected_pid )

    process.getpid <> if
        ." BAD PID" cr
        halt
    then

    trap.dispatch

    trap.ticks @ sched.DEFAULT_SLICE 4 * = if

        sched.nr_switches 5 <> if
            ." BAD SWITCH" cr
            halt
        then

        ." PASS" cr
        halt
    then

    sched.prepare_return
    mret
;

\ Инициализация

trap.init
IMAGE_END vm.init_image

context.init
process.init
sched.init

\ Создание процессов

' worker S" A" process.create 0= if halt then
' worker S" B" process.create 0= if halt then

\ Тестовый обработчик

' test_irq mtvec csr!

\ Запуск

sched.schedule
INTERVAL sched.start_rr
sched.prepare_return

mret
