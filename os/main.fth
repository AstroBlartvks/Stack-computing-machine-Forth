#include "vm.fth"

: trap_handler ( -- )
    mcause csr@

    dup 12 = if drop vm.handle_page_fault mret then
    dup 13 = if drop vm.handle_page_fault mret then
    dup 15 = if drop vm.handle_page_fault mret then

    drop
    halt
;

: init
    ' trap_handler mtvec csr!

    vm.init
;

: main
    vm.count_free_pages . cr
;

init
main
halt