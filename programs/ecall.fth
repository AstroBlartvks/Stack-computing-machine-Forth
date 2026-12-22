: handler
    mcause csr@
    mepc csr@ 1 + mepc csr!
    mret
;

' handler mtvec csr!

31 ecall +
.
halt
