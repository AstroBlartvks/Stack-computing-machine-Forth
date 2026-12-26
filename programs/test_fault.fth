#include "../os/vm.fth"
usenamespace vm
variable code_page
variable faults

: trap
    mcause csr@ 8 = if
        ." faults=" faults @ . cr
        root 0x100005 translate_address if
            ." stored=" @ . cr
        else drop then
        root 0x100040 translate_address if
            ." zero=" @ . cr
        else drop then
        halt
    then
    faults @ 1 + faults !
    handle_page_fault
    mret
;

: emit_word ( word -- )
    code_page @ !
    code_page @ 1 + code_page !
;

vm.init
0 faults !
' trap mtvec csr!
allocate_page dup code_page !
root 0 rot 0x33 map_page 0= if halt then

\ режим юзера 1337 0x100005 ! 0x100040 @ drop ecall
0x10000000 emit_word
1337 emit_word
0x10000000 emit_word
0x100005 emit_word
0x31000000 emit_word
0x10000000 emit_word
0x100040 emit_word
0x30000000 emit_word
0x12000000 emit_word
0x60000000 emit_word

0 mepc csr!
root.addr @ 3 or ptbr csr!
mret
halt
