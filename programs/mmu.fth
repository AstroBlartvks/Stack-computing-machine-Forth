512  constant page_table
0x33 constant code_flags
0x2F constant data_flags

variable result
63 allot
variable physical_result

: user
    6 7 * result !
    ecall
;

: handler
    mcause csr@ 8 = if
        physical_result @ .
    else
        mcause csr@ .
    then
    halt
;

: page_base
    6 >> 6 <<
;

: pte_addr
    6 >> page_table +
;

: setup
    ' handler mtvec csr!

    ' user page_base code_flags or
    ' user pte_addr !

    physical_result page_base data_flags or
    result pte_addr !

    page_table 1 or ptbr csr!

    ' user mepc csr!
;

setup
mret