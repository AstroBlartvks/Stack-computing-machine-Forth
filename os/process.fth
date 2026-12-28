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
    0 next_pid !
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
    \ Создаёт процесс с заданной точкой входа и именем.
    \ Пример: ' task_a S" task_a" process.create

    allocproc

    dup 0= if
        drop drop drop 0 exit
    then

    assign Proc p

    p.name !

    \ ещесделать
    \ 1. Создание адресного пространства
    \ 2. Инициализация PC, PTBR, MSTATUS
    \ 3. Регистрация процесса

    drop \ Временно убираем entry

    p
;

: userinit ( -- )
    \ Не реализовано. Готовит первый пользовательский процесс.
    \ Пример: process.userinit
;

\ Поиск процессов

: current ( -- proc )
    \ Не реализовано. Возвращает дескриптор выполняемого процесса.
    \ Пример: process.current
;

: find ( pid -- proc )
    \ Не реализовано. Ищет дескриптор процесса по PID.
    \ Пример: pid process.find
;

: getpid ( -- pid )
    \ Не реализовано. Возвращает PID текущего процесса.
    \ Пример: process.getpid
;

: getppid ( -- pid )
    \ Не реализовано. Возвращает PID родителя текущего процесса.
    \ Пример: process.getppid
;

\ Жизненный цикл

: fork ( -- pid )
    \ Не реализовано. Создаёт дочерний процесс и возвращает PID.
    \ Пример: process.fork
;

: exec ( path argv -- status )
    \ Не реализовано. Заменяет образ процесса программой по указанному пути с аргументами argv.
    \ Пример: path argv process.exec
;

: do_exit ( status -- )
    \ Не реализовано. Завершает текущий процесс с указанным кодом.
    \ Пример: status process.do_exit
;

: wait ( status_ptr -- pid )
    \ Не реализовано. Ждёт завершения дочернего процесса и передаёт его статус по указателю.
    \ Пример: status_ptr process.wait
;

: waitpid ( pid status_ptr options -- pid )
    \ Не реализовано. Ожидает дочерний процесс с учётом параметров ожидания и возвращает PID завершившегося процесса.
    \ Пример: pid status_ptr options process.waitpid
;

: kill ( pid -- status )
    \ Не реализовано. Запрашивает завершение процесса по PID.
    \ Пример: pid process.kill
;

: reparent ( proc -- )
    \ Не реализовано. Назначает нового родителя дочерним процессам указанного процесса.
    \ Пример: proc_a process.reparent
;

\ Управление состоянием

: set_state ( state proc -- )
    \ Не реализовано. Устанавливает состояние процесса.
    \ Пример: process.RUNNABLE proc_a process.set_state
;

: get_state ( proc -- state )
    \ Не реализовано. Возвращает состояние процесса.
    \ Пример: proc_a process.get_state
;

: set_killed ( proc -- )
    \ Не реализовано. Помечает процесс для завершения.
    \ Пример: proc_a process.set_killed
;

: is_killed ( proc -- flag )
    \ Не реализовано. Проверяет, запрошено ли завершение процесса.
    \ Пример: proc_a process.is_killed
;

\ Управление памятью процесса

: proc_pagetable ( proc -- pagetable )
    \ Не реализовано. Возвращает таблицу страниц процесса.
    \ Пример: proc_a process.proc_pagetable
;

: free_pagetable ( proc -- )
    \ Не реализовано. Освобождает таблицу страниц процесса.
    \ Пример: proc_a process.free_pagetable
;

: growproc ( size -- status )
    \ Не реализовано. Изменяет размер адресного пространства текущего процесса.
    \ Пример: size process.growproc
;

: sbrk ( size -- old_brk )
    \ Не реализовано. Сдвигает границу кучи и возвращает её прежнее значение.
    \ Пример: size process.sbrk
;

: alloc_page ( proc -- pa )
    \ Не реализовано. Выделяет процессу страницу и возвращает физический адрес.
    \ Пример: proc_a process.alloc_page
;

: release_pages ( proc -- )
    \ Не реализовано. Освобождает страницы процесса.
    \ Пример: proc_a process.release_pages
;

\ Диагностика

: dump ( proc -- )
    \ Не реализовано. Выводит сведения об одном процессе.
    \ Пример: proc_a process.dump
;

: procdump ( -- )
    \ Не реализовано. Выводит сведения о процессах системы.
    \ Пример: process.procdump
;
