#include "../../constants.fth"
#include "../../runq.fth"
#include "../../process.fth"
usenamespace constants

struct SysCallArgs
    cell syscall \ Номер системного вызова

    cell arg0 \ Первый аргумент
    cell arg1 \ Второй аргумент
    cell arg2 \ Третий аргумент
    cell arg3 \ Четвёртый аргумент
    cell arg4 \ Пятый аргумент
    cell arg5 \ Шестой аргумент

    cell result \ Результат системного вызова
endstruct

: syscall_handler ( ptrSyscallargs -- )
    \ Исполняет системный вызов по номеру args.syscall.
    \ Записывает результат в args.result.
    assign SysCallArgs args

    args.syscall @

    dup SYSCALL_EXIT = if
        drop
        args.arg0 @ sys_exit
        exit
    then

    dup SYSCALL_WRITE = if
        drop
        args.arg0 @
        args.arg1 @
        args.arg2 @
        sys_write args.result !
        exit
    then

    dup SYSCALL_READ = if
        drop
        args.arg0 @
        args.arg1 @
        args.arg2 @
        sys_read args.result !
        exit
    then

    dup SYSCALL_GETPID = if
        drop
        sys_getpid args.result !
        exit
    then

    dup SYSCALL_FORK = if
        drop
        sys_fork args.result !
        exit
    then

    dup SYSCALL_WAIT = if
        drop
        args.arg0 @
        sys_wait args.result !
        exit
    then

    dup SYSCALL_SBRK = if
        drop
        args.arg0 @
        sys_sbrk args.result !
        exit
    then

    dup SYSCALL_YIELD = if
        drop
        sys_yield
        0 args.result !
        exit
    then

    drop
    -1 args.result !
;

: sys_exit ( code -- )
    \ Завершает выполнение текущего процесса. code - код завершения процесса. Не возвращает управление вызывающему процессу.
    \ Пример: 0 sys_exit
    ." exit code: " . cr
    halt
;

: sys_write ( fd addr size -- written )
    \ Записывает данные из буфера в файл или устройство.
    \ fd   - файловый дескриптор.
    \ addr - виртуальный адрес буфера.
    \ size - количество байтов для записи.
    \ written - количество записанных байтов или код ошибки.
    \ Пример: 1 buffer 16 sys_write
;

: sys_read ( fd addr size -- received )
    \ Читает данные из файла или устройства в буфер.
    \ fd   - файловый дескриптор.
    \ addr - виртуальный адрес буфера.
    \ size - максимальное количество байтов для чтения.
    \ received - количество прочитанных байтов или код ошибки.
    \ Возвращает 0 при достижении конца файла.
    \ Пример: 0 buffer 16 sys_read
;

: sys_getpid ( -- pid )
    \ Возвращает идентификатор текущего процесса.
    \ pid - уникальный идентификатор процесса.
    \ Пример: sys_getpid .
    runq.rq.curr @ process.Proc.pid @
;

: sys_fork ( -- pid )
    \ Создаёт дочерний процесс на основе текущего процесса.
    \ Копирует адресное пространство и контекст родителя.
    \ Родителю возвращает PID дочернего процесса.
    \ Дочернему процессу возвращает 0.
    \ При ошибке возвращает отрицательное значение.
    \ Пример: sys_fork 0 = if ... then
;

: sys_wait ( status_addr -- pid )
    \ Ожидает завершения одного из дочерних процессов.
    \ При необходимости блокирует текущий процесс.
    \ status_addr - адрес для записи статуса завершения.
    \ Если status_addr = 0, статус не записывается.
    \ pid - PID завершившегося процесса или код ошибки.
    \ Пример: status sys_wait
;

: sys_sbrk ( increment -- old_brk )
    \ Изменяет границу динамической памяти процесса.
    \ increment - изменение размера heap в байтах.
    \ Положительное значение расширяет heap.
    \ Отрицательное значение уменьшает heap.
    \ Нулевое значение возвращает текущую границу heap.
    \ old_brk - предыдущая граница heap или -1 при ошибке.
    \ Пример: 4096 sys_sbrk
;

: sys_yield ( -- )
    \ Добровольно передаёт управление планировщику.
    \ Текущий процесс остаётся готовым к выполнению.
    \ Планировщик может выбрать другой процесс.
    \ После возобновления выполнение продолжается.
    \ Пример: sys_yield
;
