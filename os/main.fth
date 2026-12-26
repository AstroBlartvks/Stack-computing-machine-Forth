#include "vm.fth"

: handle_page_fault

;

: trap_handler ( -- )
    mcause csr@

    dup 12 = if drop handle_page_fault mret then
    dup 13 = if drop handle_page_fault mret then
    dup 15 = if drop handle_page_fault mret then

    drop
    halt
;

: init 
    ' trap_handler mtvec csr!

    vm.init    
;

: main 

;

init
main
halt
