#define UNUSED      0
#define EMBRYO      1
#define SLEEPING    2
#define RUNNABLE    3
#define RUNNING     4
#define ZOMBIE      5
#define STOPPED     6

#define PF_KTHREAD   0x01
#define PF_EXITING   0x02
#define PF_FORKING   0x04
#define PF_IDLE      0x08

variable next_pid
variable initproc
variable proc_head
variable proc_tail
variable proc_count

struct Proc
    \ Идентификация
    cell pid
    cell ppid
    cell name
    cell state
    cell flags

    \ Родственные процессы
    cell parent
    cell children

    \ Адресное пространство
    cell pagetable
    cell sz
    cell brk
    cell pages

    \ Аппаратный контекст
    cell ctx

    \ Планирование
    cell priority
    cell nice
    cell policy
    cell timeslice
    cell vruntime

    \ Статистика
    cell start_time
    cell utime
    cell stime
    cell switches

    \ Ожидание
    cell chan
    cell wakeup_time

    \ Завершение
    cell killed
    cell exit_code

    \ Системные ресурсы
    cell files
    cell cwd

    \ Связные списки процессов
    cell next
    cell prev

    \ Очередь планировщика
    cell run_next
    cell run_prev
endstruct

: init ( -- )
;


\ Создание и уничтожение

: allocpid ( -- pid )
;

: allocproc ( -- proc )
;

: freeproc ( proc -- )
;

: create ( entry name -- proc )
;

: userinit ( -- )
;


\ Поиск процессов

: current ( -- proc )
;

: find ( pid -- proc )
;

: getpid ( -- pid )
;

: getppid ( -- pid )
;


\ Жизненный цикл

: fork ( -- pid )
;

: exec ( path argv -- status )
;

: do_exit ( status -- )
;

: wait ( status_ptr -- pid )
;

: waitpid ( pid status_ptr options -- pid )
;

: kill ( pid -- status )
;

: reparent ( proc -- )
;


\ Управление состоянием

: set_state ( state proc -- )
;

: get_state ( proc -- state )
;

: set_killed ( proc -- )
;

: is_killed ( proc -- flag )
;


\ Управление памятью процесса

: proc_pagetable ( proc -- pagetable )
;

: free_pagetable ( proc -- )
;

: growproc ( size -- status )
;

: sbrk ( size -- old_brk )
;

: alloc_page ( proc -- pa )
;

: release_pages ( proc -- )
;


\ Диагностика

: dump ( proc -- )
;

: procdump ( -- )
;