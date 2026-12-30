struct SyscallInput
    cell syscall
    cell arg2
    cell arg3
    cell arg4
endstruct

: syscall_handler ( ptrSyscallInput -- )
    drop
;

: sys_exit ( -- )
;

: sys_write ( -- )
;

: sys_read ( -- )
;

: sys_getpid ( -- )
;

: sys_fork ( -- )
;

: sys_wait ( -- )
;

: sys_sbrk ( -- )
;

: sys_yield ( -- )
;
