#include "vm.fth"


: init 
    vm.init

    vm.allocate_page . cr
    vm.allocate_page . cr
    vm.allocate_page . cr
    vm.allocate_page . cr
    4160 vm.free_page 
    vm.used_pages 2 + @ . cr
    vm.allocate_page . cr
    vm.used_pages 2 + @ . cr
    
;

: main 

;

init
main
halt
