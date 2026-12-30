#include "../../constants.fth"
#include "../../runq.fth"
#include "../../process.fth"
#include "../../sched.fth"
#include "../../vm.fth"

usenamespace constants

struct SysCallArgs
    \ Стуктура аргументов syscall'ов
    cell syscall \ Номер системного вызова

    cell arg0 \ Первый аргумент
    cell arg1 \ Второй аргумент
    cell arg2 \ Третий аргумент
    cell arg3 \ Четвёртый аргумент
    cell arg4 \ Пятый аргумент
    cell arg5 \ Шестой аргумент

    cell result \ Результат системного вызова
endstruct

variable restart

: user_byte ( ptr rights -- physical-or-0 )
    \ Проверяет доступ к пользовательскому байту.
    \ Пример: ptr 0x28 user_byte
    vm.cp_right !

    process.current process.proc_pagetable
    vm.cp_root !

    dup 2 >> vm.cp_va !

    vm.cp_page

    dup 0= if
        drop drop 0 exit
    then

    2 <<
    swap 3 and +
;

: block ( channel -- )
    \ Блокирует процесс до наступления события.
    \ Пример: sched.RX_CHANNEL block
    sched.sleep
    process.current 0= restart !
;

: sys_sleep ( ticks -- status )
    \ Приостанавливает процесс на указанное количество тиков.
    \ Пример: 10 sys_sleep
    dup 0 < if
        drop -1 exit
    then

    dup 0= if
        drop
        sched.resched
        0 exit
    then

    sched.rr_active @ 0=
    sched.depth @ or if
        drop -1 exit
    then

    sched.sleep_ticks
    0
;

: sys_exit ( code -- )
    \ Завершает выполнение текущего процесса. code - код завершения процесса. Не возвращает управление вызывающему процессу.
    \ Пример: 0 sys_exit
    process.do_exit
;

: sys_write ( fd addr size -- written )
    \ Отправляет один байт в stdout. При занятом UART блокирует процесс.
    \ Пример: 1 buffer 1 sys_write
    dup 0= if
        drop drop drop 0 exit
    then

    0 < if
        drop drop -1 exit
    then

    swap 1 <> if
        drop -1 exit
    then

    0x24 user_byte ( as physical )

    dup 0= if
        drop -1 exit
    then

    OUT_STATUS @ 1 and 0= if
        drop

        sched.TX_CHANNEL block

        -1 exit
    then

    c@ OUT_PORT !
    1
;

: sys_read ( fd addr size -- received )
    \ Читает один байт из stdin. При отсутствии данных блокирует процесс.
    \ Пример: 0 buffer 1 sys_read
    dup 0= if
        drop drop drop 0 exit
    then

    0 < if
        drop drop -1 exit
    then

    swap if
        drop -1 exit
    then

    0x28 user_byte ( as physical )

    dup 0= if
        drop -1 exit
    then

    IN_STATUS @ 1 and 0= if
        drop
        sched.RX_CHANNEL block
        -1 exit
    then

    IN_PORT @ swap c!
    1
;

: sys_getpid ( -- pid )
    \ Возвращает PID текущего процесса.
    \ Пример: sys_getpid
    process.getpid
;

: sys_fork ( -- pid )
    \ Создание процесса через ecall пока не поддерживается.
    \ Пример: sys_fork

    -1
;

: sys_sbrk ( increment -- old_brk )
    \ Изменение кучи через ecall пока не поддерживается.
    \ Пример: 64 sys_sbrk

    drop -1
;

: sys_wait ( status_ptr -- pid )
    \ Ожидает завершения любого дочернего процесса.
    \ Пример: 0 sys_wait
    dup if
        dup 3 and if
            drop -1 exit
        then

        0x28 user_byte ( as physical )

        dup 0= if
            drop -1 exit
        then

        2 >>
    then

    -1 swap 1 process.waitpid ( as pid )

    dup 0= if
        process.current block
    then
;

: sys_yield ( -- )
    \ Запрашивает добровольную передачу управления.
    \ Пример: sys_yield
    sched.resched
;

: syscall_handler ( ptrSyscallargs -- )
    \ Исполняет системный вызов по номеру args.syscall.
    \ Записывает результат в args.result.
    assign SysCallArgs args

    0 restart !
    -1 args.result !
    args.syscall @

    dup SYSCALL_SLEEP = if
        drop
        args.arg0 @ sys_sleep
        args.result !
        exit
    then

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
