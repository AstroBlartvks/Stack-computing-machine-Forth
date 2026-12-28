#include "vm.fth"
#include "context.fth"
#include "timer.fth"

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
    \ Не реализовано. Готовит список процессов и учёт идентификаторов.
    \ Пример: process.init

    0 next_pid !
;

\ Создание и уничтожение

: allocpid ( -- pid )
    \ Выделяет идентификатор нового процесса.
    \ Пример: process.allocpid
    next_pid @ dup 1 + next_pid !
;

: allocproc ( -- proc )
    \ Выделяет дескриптор процесса.
    \ Пример: process.allocproc
    Proc.size vm.malloc
    dup 0= if
        vm.MLC_ERR_HLT vm.if_malloc_bad
    then

    assign Proc ptrProc
    allocpid ptrProc.pid !

    context.Context.size vm.malloc
    dup 0= if
        vm.MLC_ERR_HLT vm.if_malloc_bad
    then

    assign context.Context ctx
    ctx ptrProc.ctx !

    EMBRYO ptrProc.state !
    timer.get_time
    ptrProc.start_time_hi !
    ptrProc.start_time_lo !
    ptrProc
;

: freeproc ( proc -- )
    \ Освобождает дескриптор процесса.
    \ Пример: proc_a process.freeproc
    assign Proc proc

    proc.ctx context.unload 0 =
    if
        exit
    then
    proc.ctx vm.free

    proc.run_prev assign Proc prevProcRun
    proc.run_next assign Proc nextProcRun
    prevProcRun 0 <> nextProcRun 0 <> and
    if
        nextProcRun prevProcRun.run_next !
        prevProcRun nextProcRun.run_prev !
    else
        prevProcRun 0 <>
        if
            prevProcRun.run_next 0 !
        else
            nextProcRun.run_prev 0 !
        then
    then

    proc.prev assign Proc prevProc
    proc.next assign Proc nextProc

    prevProc 0 <> nextProc 0 <> and
    if
        nextProc prevProc.next !
        prevProc nextProc.prev !
    else
        prevProc 0 <>
        if
            prevProc.next 0 !
        else
            nextProc.prev 0 !
        then
    then

    proc vm.free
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
