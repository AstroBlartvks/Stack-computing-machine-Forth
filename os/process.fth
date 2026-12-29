#include "vm.fth"
#include "context.fth"
#include "timer.fth"
#include "sched.fth"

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

struct Frame
    cell pa
    cell link
endstruct

: alloc_page ( proc -- pa )
    \ Выделяет чистую страницу процесса.
    \ Пример: proc_a process.alloc_page
    assign Proc p

    Frame.size vm.malloc
    dup 0= if exit then

    vm.allocate_page
    dup 0= if
        swap vm.free exit
    then

    dup vm.clear_page
    over Frame.pa !

    p.pages @ over Frame.link !
    dup p.pages !

    Frame.pa @
;

: init ( -- )
    \ Инициализирует общий список процессов.
    \ Пример: process.init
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
    sched.rq.head @ p = sched.rq.tail @ p = or if exit then
    sched.rq.curr @ p = sched.rq.idle @ p = or if exit then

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

: create ( entry name -- proc )
    \ Создаёт процесс из встроенной программы.
    \ Пример: ' task_a S" task_a" process.create
    allocproc dup 0= if
        drop drop drop 0 exit
    then

    assign Proc p

    p.name !

    p prepare 0= if
        p discard
        0 exit
    then

    current p.parent !
    getpid p.ppid !

    sched.DEFAULT_SLICE p.timeslice !
    sched.DEFAULT_PRIO p.priority !

    RUNNABLE p.state !

    p
;

: first_task ( -- )
    \ Тестовый пользовательский процесс.
    \ Пример: process.first_task
    begin
        1
    while
    repeat
;

: userinit ( -- )
    \ Создаёт первый пользовательский процесс.
    \ Пример: process.userinit
    initproc @ if exit then

    ' first_task S" init" create initproc !
;

: current ( -- proc )
    \ Возвращает текущий процесс.
    \ Пример: process.current
    sched.rq.curr @
;

: find ( pid -- proc )
    \ Ищет процесс по PID. При отсутствии возвращает 0.
    \ Пример: 2 process.find
    proc_head @

    begin dup while
        2dup Proc.pid @ = if
            swap drop exit
        then

        Proc.next @
    repeat

    swap drop
;

: getpid ( -- pid )
    \ Возвращает PID текущего процесса.
    \ Пример: process.getpid
    current dup if Proc.pid @ then
;

: getppid ( -- pid )
    \ Возвращает PID родительского процесса.
    \ Пример: process.getppid
    current dup if Proc.ppid @ then
;

: set_state ( state proc -- )
    Proc.state !
;

: get_state ( proc -- state )
    Proc.state @
;

: set_killed ( proc -- )
    1 swap Proc.killed !
;

: is_killed ( proc -- flag )
    Proc.killed @
;

: proc_pagetable ( proc -- pagetable )
    Proc.pagetable @
;

: kill ( pid -- status )
    \ Запрашивает завершение процесса.
    \ Пример: 2 process.kill
    find dup 0= if
        drop -1 exit
    then

    dup initproc @ =
    over get_state ZOMBIE = or
    if
        drop -1 exit
    then

    set_killed
    0
;

: growproc ( size -- status )
    current dup 0= if
        drop drop -1 exit
    then

    resize
;

: sbrk ( size -- old_brk )
    current dup 0= if
        drop drop -1 exit
    then

    Proc.brk @ swap growproc
    if drop -1 then
;
