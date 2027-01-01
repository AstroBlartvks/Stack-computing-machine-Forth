#include "vm.fth"
#include "context.fth"
#include "timer.fth"
#include "runq.fth"

#define UNUSED   0 \ Свободная запись таблицы процессов.
#define EMBRYO   1 \ Дескриптор в процессе создания.
#define SLEEPING 2 \ Ожидание события или срока пробуждения.
#define RUNNABLE 3 \ Готовность к выполнению на процессоре.
#define RUNNING  4 \ Выполнение на процессоре.
#define ZOMBIE   5 \ Завершённый процесс, статус которого ещё ожидает родителя.
#define STOPPED  6 \ Приостановленный процесс.

#define PF_KTHREAD 0x01 \ Признак потока ядра.
#define PF_EXITING 0x02 \ Признак начатого завершения процесса.
#define PF_FORKING 0x04 \ Признак создания дочернего процесса.
#define PF_IDLE    0x08 \ Признак фонового процесса простоя.

variable next_pid \ Следующий идентификатор для выдачи.
variable initproc \ Указатель на первый пользовательский процесс.
variable proc_head \ Начало общего списка процессов.
variable proc_tail \ Конец общего списка процессов.
variable proc_count \ Число процессов в общем списке.

struct Proc
    \ Описывает процесс, его память, связи и состояние выполнения.
    \ Идентификация
    cell pid \ Идентификатор процесса
    cell ppid \ Идентификатор родителя
    cell name \ Имя процесса
    cell state \ Состояние жизненного цикла
    cell flags \ Битовая маска признаков процесса

    cell entry \ Точка входа программы

    \ Родственные процессы
    cell parent \ Указатель на родительский процесс
    cell children \ Список дочерних процессов

    \ Адресное пространство
    cell pagetable \ Корень таблицы страниц
    cell sz \ Размер адресного пространства
    cell brk \ Текущая граница кучи
    cell pages \ Страницы, закреплённые за процессом

    \ Аппаратный контекст
    cell ctx \ Указатель на аппаратный контекст

    \ Планирование
    cell priority \ Приоритет для выбора задачи
    cell nice \ Поправка к приоритету
    cell policy \ Политика планирования
    cell timeslice \ Квант процессорного времени
    cell vruntime \ Виртуальное время выполнения

    \ Статистика
    cell start_time_lo \ Момент запуска.lo
    cell start_time_hi \ Момент запуска.hi
    cell utime \ Время выполнения в пользовательском режиме
    cell stime \ Время выполнения в ядре
    cell switches \ Число переключений контекста

    \ Ожидание
    cell chan \ Канал ожидания события
    cell wakeup_time \ Срок пробуждения по таймеру

    \ Завершение
    cell killed \ Признак запроса на завершение
    cell exit_code \ Код завершения для родителя

    \ Системные ресурсы
    cell files \ Открытые файлы процесса
    cell cwd \ Текущий рабочий каталог

    \ Связные списки процессов
    cell next \ Следующий процесс в общем списке
    cell prev \ Предыдущий процесс в общем списке

    \ Очередь планировщика
    cell run_next \ Следующий процесс в очереди выполнения
    cell run_prev \ Предыдущий процесс в очереди выполнения
endstruct

: init ( -- )
    \ Инициализирует общий список процессов.
    \ Пример: process.init
    runq.init
    1 next_pid !
    0 proc_head !
    0 proc_tail !
    0 proc_count !
    0 initproc !
;

\ Создание и уничтожение

: allocpid ( -- pid )
    \ Выделяет идентификатор нового процесса.
    \ Пример: process.allocpid
    next_pid @ dup 1 + next_pid !
;

: allocproc ( -- proc-or-0 )
    \ Выделяет процесс и добавляет его в общий список.
    \ Пример: process.allocproc
    Proc.size vm.malloc
    dup 0=
    if
        exit
    then

    assign Proc p

    p 2 >> dup Proc.size 2 >> +
    begin
        2dup <
    while
        1 -
        0 over !
    repeat
    drop drop

    context.Context.size vm.malloc
    dup 0=
    if
        p vm.free
        exit
    then
    p.ctx !

    context.CTX_NONE p.ctx @ context.Context.id !
    p p.ctx @ context.Context.owner !
    0 p.ctx @ context.Context.saved !
    0 p.ctx @ context.Context.buffer !
    0 p.ctx @ context.Context.last_used !

    allocpid p.pid !
    EMBRYO p.state !

    timer.get_time
    p.start_time_hi !
    p.start_time_lo !

    proc_tail @ p.prev !

    p.prev @ if
        p p.prev @ Proc.next !
    else
        p proc_head !
    then

    p proc_tail !
    proc_count @ 1 + proc_count !

    p
;

: freeproc ( proc -- )
    \ Освобождает дескриптор снятого с очереди процесса.
    \ Пример: proc_a process.freeproc
    dup 0= if drop exit then

    assign Proc p
    p.state @ RUNNING = if exit then

    p.run_prev @ p.run_next @ or if exit then
    runq.rq.head @ p = runq.rq.tail @ p = or if exit then
    runq.rq.curr @ p = runq.rq.idle @ p = or if exit then

    p.pagetable @ p.pages @ or p.children @ or if exit then
    p.files @ p.cwd @ or p.parent @ or if exit then

    p.ctx @ 0= if exit then
    p.ctx @ context.Context.owner @ p <> if exit then
    p.ctx @ context.Context.buffer @ if exit then

    p.ctx @ context.Context.id @

    dup context.CTX_NONE = if
        drop
    else
        dup 0 <= over constants.CTX_COUNT >= or
        if drop exit then

        dup context.current =
        if drop exit then

        dup context.ctx_table + @ p.ctx @ <>
        if drop exit then

        0 over context.ctx_table + !
        context.release
    then

    p.prev @ if
        p.next @ p.prev @ Proc.next !
    else
        p.next @ proc_head !
    then

    p.next @ if
        p.prev @ p.next @ Proc.prev !
    else
        p.prev @ proc_tail !
    then

    initproc @ p = if
        0 initproc !
    then

    proc_count @ 1 - proc_count !

    p.ctx @ vm.free
    p vm.free
;

: current ( -- proc )
    \ Возвращает процесс, выбранный планировщиком, или 0.
    \ Пример: process.current
    runq.rq.curr @
;

: find ( pid -- proc )
    \ Ищет PID в общем списке. При промахе возвращает 0.
    \ Пример: 1 process.find
    proc_head @
    begin dup while
        2dup Proc.pid @ = if swap drop exit then
        Proc.next @
    repeat
    swap drop
;

: getpid ( -- pid )
    \ Возвращает PID текущего процесса или 0.
    \ Пример: process.getpid
    current dup if Proc.pid @ then
;

: getppid ( -- pid )
    \ Возвращает PID родителя или 0.
    \ Пример: process.getppid
    current dup if Proc.ppid @ then
;

: queued ( proc -- flag )
    \ Проверяет связи и учитывает очередь из одного процесса.
    \ Пример: p process.queued
    dup 0= if exit then
    assign Proc p
    p.run_prev @ p.run_next @ or 0 <>
    runq.rq.head @ p = or
;

: dequeue ( proc -- )
    \ Исключает задачу из очереди, сохраняя общий список.
    \ Пример: p process.dequeue
    dup queued 0= if drop exit then
    assign Proc p
    p.run_prev @ if
        p.run_next @ p.run_prev @ Proc.run_next !
    else
        p.run_next @ runq.rq.head !
    then
    p.run_next @ if
        p.run_prev @ p.run_next @ Proc.run_prev !
    else
        p.run_prev @ runq.rq.tail !
    then
    0 p.run_prev !
    0 p.run_next !
    runq.rq.nr_running @ 1 - runq.rq.nr_running !
;

: enqueue ( proc -- )
    \ Ставит готовую задачу в хвост один раз.
    \ Пример: p process.enqueue
    dup 0= if drop exit then
    assign Proc p
    p.state @ RUNNABLE <> p queued or if exit then
    runq.rq.tail @ p.run_prev !
    0 p.run_next !
    p.run_prev @ if
        p p.run_prev @ Proc.run_next !
    else
        p runq.rq.head !
    then
    p runq.rq.tail !
    runq.rq.nr_running @ 1 + runq.rq.nr_running !
;

: set_state ( state proc -- )
    \ Меняет состояние и обновляет очередь готовых задач.
    \ Пример: process.RUNNABLE p process.set_state
    dup 0= if drop drop exit then
    assign Proc p
    p.state !
    p.state @ RUNNABLE = if p enqueue else p dequeue then
;

: get_state ( proc -- state )
    \ Читает состояние процесса.
    \ Пример: p process.get_state
    Proc.state @
;

: set_killed ( proc -- )
    \ Ставит флаг завершения.
    \ Пример: p process.set_killed
    1 swap Proc.killed !
;

: is_killed ( proc -- flag )
    \ Читает флаг завершения.
    \ Пример: p process.is_killed
    Proc.killed @
;

: proc_pagetable ( proc -- pagetable )
    \ Возвращает указатель на PgTBL.
    \ Пример: p process.proc_pagetable
    Proc.pagetable @
;

: kill ( pid -- status )
    \ Ставит флаг завершения. Отказывает для init и зомби.
    \ Пример: 2 process.kill
    find dup 0= if drop -1 exit then
    dup initproc @ = over get_state ZOMBIE = or
    if drop -1 exit then
    dup set_killed
    dup get_state SLEEPING = if RUNNABLE swap set_state else drop then
    0
;

: dump ( proc -- )
    \ Печатает PID, PPID, состояние и номер банка.
    \ Пример: p process.dump
    dup 0= if drop exit then
    assign Proc p
    ." pid=" p.pid @ .
    ."  ppid=" p.ppid @ .
    ."  state=" p.state @ .
    ."  bank=" p.ctx @ context.Context.id @ . cr
;

: procdump ( -- )
    \ Печатает общий список процессов.
    \ Пример: process.procdump
    proc_head @
    begin dup while
        dup dump Proc.next @
    repeat drop
;

: buffer_alloc ( -- buf )
    \ Выделяет девять соседних кадров. Возвращает словный адрес или 0.
    \ Пример: process.buffer_alloc
    vm.frame_start @ 0
    begin over constants.SDRAM_END <= while
        over vm.allocated if
            drop 0
        else
            1 +
            dup 9 = if
                drop 512 -
                dup 576 +
                begin 2dup < while
                    64 -
                    dup vm.bitmap_bit over @ or swap !
                    dup vm.clear_page
                repeat
                drop
                vm.available @ 9 - vm.available !
                exit
            then
        then
        swap 64 + swap
    repeat
    drop drop 0
;

: buffer_free ( buf -- )
    \ Возвращает девять кадров образа контекста.
    \ Пример: buf process.buffer_free
    dup vm.frame_ok 0= if drop exit then
    dup 576 +
    begin 2dup < while
        64 - dup vm.free_page
    repeat drop drop
;

struct Frame
    cell pa
    cell link
endstruct

: alloc_page ( proc -- pa )
    \ Выделяет чистый кадр и добавляет в начало списка. Вызывать из push_mapping.
    \ Пример: p process.alloc_page
    assign Proc p
    Frame.size vm.malloc dup 0= if exit then
    vm.allocate_page dup 0= if swap vm.free exit then
    dup vm.clear_page
    over Frame.pa !
    p.pages @ over Frame.link !
    dup p.pages !
    Frame.pa @
;

: pop_page ( proc -- )
    \ Освобождает последний добавленный кадр после снятия отображения.
    \ Пример: p process.pop_page
    assign Proc p
    p.pages @ dup 0= if drop exit then
    dup Frame.link @ p.pages !
    dup Frame.pa @ vm.free_page
    vm.free
;

: release_pages ( proc -- )
    \ Освобождает кадры после удаления корня.
    \ Пример: p process.release_pages
    dup Proc.pagetable @ if drop exit then
    begin dup Proc.pages @ while dup pop_page repeat drop
;

: free_pagetable ( proc -- )
    \ Удаляет неактивную таблицу. При ошибке сохраняет указатель.
    \ Пример: p process.free_pagetable
    assign Proc p
    p.pagetable @ dup 0= if drop exit then
    dup vm.destroy_page_table if
        vm.free 0 p.pagetable !
    else drop then
;

: push_mapping ( va flags proc -- ok )
    \ Создаёт отображение нового кадра. При ошибке возвращает кадр.
    \ Пример: va flags p process.push_mapping
    assign Proc p
    p.pagetable @ swap rot swap
    p
    alloc_page dup
    0= if
        drop drop drop drop 0 exit
    then
    swap
    vm.map_page dup
    0= if
        p pop_page
    then
;

: round_page ( n -- end )
    \ Округляет число слов вверх до границы страницы.
    \ Пример: 65 process.round_page
    63 + constants.PAGE_BASE_MASK and
;

: trim_heap ( end proc -- ok )
    \ Снимает верхние страницы кучи до выровненной границы.
    \ Пример: end p process.trim_heap
    assign Proc p
    begin dup p.sz @ < while
        p.pagetable @ p.sz @ 64 - vm.translate_address
        0= if drop drop 0 exit then
        p.pages @ Frame.pa @ <> if drop 0 exit then
        p.pagetable @ p.sz @ 64 - vm.unmap_page
        0= if drop 0 exit then
        p pop_page
        p.sz @ 64 - p.sz !
    repeat drop 1
;

: resize ( delta proc -- status )
    \ Изменяет кучу на указанное число слов. Возвращает 0 или -1.
    \ Пример: 64 p process.resize
    assign Proc p
    dup constants.HEAP_END p.brk @ - >
    over constants.HEAP_BASE p.brk @ - < or if drop -1 exit then
    p.brk @ +
    dup round_page p trim_heap 0= if drop -1 exit then
    begin dup round_page p.sz @ > while
        p.sz @ constants.PTE_USER_RW p push_mapping 0= if
            p.brk @ round_page p trim_heap drop
            drop -1 exit
        then
        p.sz @ 64 + p.sz !
    repeat
    p.brk ! 0
;

: growproc ( size -- status )
    \ Меняет размер кучи текущего процесса в словах.
    \ Пример: 64 process.growproc
    current dup 0= if drop drop -1 exit then resize
;

: sbrk ( size -- old_brk )
    \ Возвращает старую границу кучи или -1 при отказе.
    \ Пример: 64 process.sbrk
    current dup 0= if drop drop -1 exit then
    Proc.brk @ swap growproc if drop -1 then
;

: reparent ( proc -- )
    \ Передаёт детей процесса под опеку init.
    \ Пример: p process.reparent
    assign Proc p
    initproc @ 0= p initproc @ = or if exit then
    proc_head @
    begin dup while
        dup Proc.parent @ p = if
            initproc @ over Proc.parent !
            initproc @ Proc.pid @ over Proc.ppid !
        then
        Proc.next @
    repeat drop
;

: discard ( proc -- )
    \ Удаляет незапущенный процесс или подготовленный к сборке зомби.
    \ Пример: p process.discard
    dup 0= if drop exit then
    assign Proc p
    p current = p.state @ RUNNING = or if exit then
    p runq.rq.idle @ = p initproc @ = or if exit then
    p.files @ p.cwd @ or p.children @ or if exit then
    p.ctx @ context.Context.id @ context.CTX_NONE <> if
        p.ctx @ context.unload 0= if exit then
    then
    p free_pagetable
    p.pagetable @ if exit then
    p dequeue
    p release_pages
    p.ctx @ context.Context.buffer @ buffer_free
    0 p.ctx @ context.Context.buffer !
    p reparent
    0 p.parent !
    p freeproc
;

: prepare ( entry proc -- ok )
    \ Готовит корень, копию кода и начальный образ контекста.
    \ Пример: entry p process.prepare
    assign Proc p
    dup 0 <= over vm.frame_start @ 64 - >= or
    if
        drop 0 exit
    then

    dup p.entry !

    vm.PgTBL.size vm.malloc dup
    0= if
        drop drop 0 exit
    then
    dup vm.create_page_table
    0= if
        vm.free drop 0 exit
    then

    p.pagetable !
    dup constants.PAGE_BASE_MASK and ( as va )
    constants.PTE_USER_X ( as flags )
    p
    push_mapping
    0= if
        drop 0 exit
    then

    dup
    p.pages @ Frame.pa @ ( as p.pages.pa )
    vm.copy_page

    dup 63 and 0 <>
    if
        dup
        constants.PAGE_BASE_MASK and 64 + (as va)
        dup constants.PTE_USER_X (as flags_x)
        p
        push_mapping
        0= if
            drop drop 0 exit
        then
        p.pages @ Frame.pa @
        vm.copy_page
    then

    buffer_alloc dup
    0= if
        drop drop 0 exit
    then

    dup p.ctx @
    context.Context.buffer !

    swap over constants.CTX_PC + !

    p.pagetable @ vm.PgTBL.addr @ constants.PTBR_MULTI or
    over constants.CTX_PTBR + !

    256 over constants.CTX_LSP + !
    0 over constants.CTX_ESP + !
    0 swap constants.CTX_MSTATUS + !

    1 p.ctx @ context.Context.saved !

    constants.HEAP_BASE p.brk !
    constants.HEAP_BASE p.sz !
    1
;

: create ( entry name -- proc )
    \ Создаёт задачу из короткого встроенного кода. При ошибке возвращает 0.
    \ Пример: ' task_a S" task_a" process.create
    allocproc dup 0= if drop drop drop 0 exit then
    assign Proc p
    p.name !
    p prepare 0= if p discard 0 exit then
    current p.parent !
    getpid p.ppid !
    runq.DEFAULT_SLICE p.timeslice !
    runq.DEFAULT_PRIO p.priority !
    RUNNABLE p set_state
    p
;

: first_task ( -- )
    \ Тестовый цикл init. Не возвращается.
    \ Пример: process.first_task
    begin 1 while repeat
;

: userinit ( -- )
    \ Создаёт init один раз. При ошибке initproc остаётся нулевым.
    \ Пример: process.userinit
    initproc @ if exit then
    ' first_task S" init" create initproc !
;

: do_exit ( status -- )
    \ Завершает процесс и пробуждает ожидающего родителя.
    \ Пример: 42 process.do_exit
    current dup 0= if
        drop drop exit
    then

    assign Proc p

    p initproc @ = if
        drop exit
    then

    p.exit_code !

    initproc @ if
        p reparent
    then

    ZOMBIE p set_state
    p.parent @ dup if
        dup Proc.state @ SLEEPING =
        over Proc.chan @ p.parent @ = and
        if
            0 over Proc.chan !
            RUNNABLE swap set_state
        else
            drop
        then

    else
        drop
    then

    0 runq.rq.curr !
    1 runq.rq.need_resched !
;

: reap ( status_ptr proc -- pid )
    \ Собирает зомби и пишет статус в память ядра, если адрес задан.
    \ Пример: status p process.reap
    assign Proc p
    p.ctx @ context.Context.id @ context.CTX_NONE <> if
        p.ctx @ context.unload 0= if drop -2 exit then
    then
    p.files @ p.cwd @ or if drop -2 exit then
    p free_pagetable
    p.pagetable @ if drop -2 exit then
    dup if p.exit_code @ swap ! else drop then
    p.pid @ p discard
;

variable nonblock
variable wanted
variable has_child

: waitpid ( pid status_ptr options -- pid )
    \ Проверяет ребёнка без блокировки. Флаг 1 возвращает 0 для живого ребёнка.
    \ Пример: 2 status 0 process.waitpid
    dup 0 <> over 1 <> and if drop drop drop -1 exit then
    nonblock !
    swap wanted !
    current 0= if drop -1 exit then
    0 has_child !
    proc_head @
    begin dup while
        dup Proc.parent @ current =
        over Proc.pid @ wanted @ = wanted @ -1 = or and if
            1 has_child !
            dup get_state ZOMBIE = if reap exit then
        then
        Proc.next @
    repeat drop drop
    has_child @ 0= if -1 exit then
    nonblock @ if 0 exit then
    -2
;

: wait ( status_ptr -- pid )
    \ Проверяет любого ребёнка. Возвращает PID, -1 или -2.
    \ Пример: status process.wait
    -1 swap 0 waitpid
;

: pick_ready ( -- proc )
    \ Возвращает голову очереди без удаления или 0.
    \ Пример: process.pick_ready
    runq.rq.head @
;

: saved_buf ( proc -- buf )
    \ Возвращает образ выгруженного процесса или 0.
    \ Пример: p process.saved_buf
    dup 0= if exit then
    Proc.ctx @
    dup context.Context.id @ context.CTX_NONE <>
    over context.Context.saved @ 0= or if drop 0 exit then
    context.Context.buffer @
;

: third ( a b c -- a b c a )
    \ Копирует третью ячейку на вершину.
    \ Пример: 1 2 3 process.third
    rot dup >r rot rot r>
;

: clone_heap ( child -- ok )
    \ Копирует приватные страницы кучи текущего процесса.
    \ Пример: child process.clone_heap
    assign Proc child
    current Proc.brk @ constants.HEAP_BASE - child resize if 0 exit then
    constants.HEAP_BASE
    begin dup child.sz @ < while
        current proc_pagetable over vm.translate_address
        0= if drop drop 0 exit then
        child proc_pagetable third vm.translate_address
        0= if drop drop drop 0 exit then
        vm.copy_page
        64 +
    repeat drop 1
;

: same_string ( a b -- flag )
    \ Сравнивает две строки ядра с нулём в конце.
    \ Пример: a b process.same_string
    begin
        2dup @ swap @ =
    while
        dup @ 0= if drop drop 1 exit then
        1 + swap 1 + swap
    repeat drop drop 0
;

#define ARG_BASE 0x220000
variable extra_entry
variable extra_path

: register_program ( entry path -- )
    \ Регистрирует ещё одну встроенную программу. Строка должна жить до конца работы.
    \ Пример: ' task S" /task" process.register_program
    extra_path ! extra_entry !
;

: lookup_program ( path -- entry )
    \ Находит точку входа по строке ядра.
    \ Пример: S" /init" process.lookup_program
    dup 0= if exit then
    dup S" /init" same_string if drop ' first_task exit then
    extra_path @ dup 0= if drop drop 0 exit then
    same_string if extra_entry @ else 0 then
;

variable arg_page
variable arg_pos

: copy_arg ( str -- ok )
    \ Копирует строку с нулём в оставшуюся часть страницы аргументов.
    \ Пример: str process.copy_arg
    begin arg_pos @ 64 < while
        dup @ dup arg_page @ arg_pos @ + !
        arg_pos @ 1 + arg_pos !
        0= if drop 1 exit then
        1 +
    repeat drop 0
;

: put_args ( argv proc -- ok )
    \ Копирует до семи строк из ядра. Передаёт адрес в TOS.
    \ Пример: argv p process.put_args
    assign Proc p
    dup 0= if drop 1 exit then
    ARG_BASE constants.PTE_USER_R p push_mapping 0= if drop 0 exit then
    p.pages @ Frame.pa @ arg_page !
    8 arg_pos !
    0
    begin 2dup + @ while
        dup 7 >= if drop drop 0 exit then
        ARG_BASE arg_pos @ + over arg_page @ + !
        2dup + @ copy_arg 0= if drop drop 0 exit then
        1 +
    repeat drop drop
    ARG_BASE p saved_buf constants.CTX_TOS + !
    1 p saved_buf constants.CTX_DSP + !
    1
;

: clone_args ( child -- ok )
    \ Копирует страницу argv, если она есть у родителя.
    \ Пример: child process.clone_args
    assign Proc child
    current proc_pagetable ARG_BASE vm.translate_address
    0= if drop 1 exit then
    ARG_BASE constants.PTE_USER_R child push_mapping
    0= if drop 0 exit then
    child.pages @ Frame.pa @ vm.copy_page 1
;

: fork ( -- pid )
    \ Копирует выгруженную задачу. При непустом D верх зарезервирован под результат.
    \ Пример: process.fork
    current saved_buf dup 0= if drop -1 exit then
    current Proc.entry @ current Proc.name @ create
    dup 0= if drop drop -1 exit then
    assign Proc child
    child clone_args 0= if drop child discard -1 exit then
    child clone_heap 0= if drop child discard -1 exit then
    child saved_buf
    0
    begin dup constants.CTX_WORDS < while
        third over + @
        third third + !
        1 +
    repeat drop
    child.pagetable @ vm.PgTBL.addr @ constants.PTBR_MULTI or
    over constants.CTX_PTBR + !
    dup constants.CTX_DSP + @ 0= if
        1 over constants.CTX_DSP + !
        swap 1 over constants.CTX_DSP + ! swap
    then
    0 swap constants.CTX_TOS + !
    child.pid @ swap constants.CTX_TOS + !
    child.pid @
;

: exec ( path argv -- status )
    \ Загружает встроенный образ с аргументами. При отказе сохраняет старый.
    \ Пример: S" /init" 0 process.exec
    current saved_buf 0= if drop drop -1 exit then
    current assign Proc p
    p.pagetable @ vm.PgTBL.addr @
    ptbr csr@ constants.PTBR_BASE_MASK and = if drop drop -1 exit then
    swap dup lookup_program dup 0= if drop drop drop -1 exit then
    swap create dup 0= if drop drop -1 exit then
    swap over put_args 0= if discard -1 exit then
    p free_pagetable
    p.pagetable @ if discard -1 exit then
    p release_pages
    p.ctx @ context.Context.buffer @ buffer_free
    dup Proc.pagetable @ p.pagetable !
    dup Proc.pages @ p.pages !
    dup saved_buf p.ctx @ context.Context.buffer !
    dup Proc.entry @ p.entry !
    dup Proc.name @ p.name !
    constants.HEAP_BASE p.brk !
    constants.HEAP_BASE p.sz !
    0 over Proc.pages !
    0 over Proc.pagetable !
    0 over Proc.ctx @ context.Context.buffer !
    discard 0
;
