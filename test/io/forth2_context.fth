#include "../../os/context.fth"

variable image 528 allot
context.init
1 context.clear
4 1 constants.CTX_DSP context.write
11 1 constants.CTX_TOS context.write
22 1 constants.CTX_NOS context.write
33 1 3 context.dstack_write
44 1 2 context.dstack_write
254 1 constants.CTX_LSP context.write
179 1 constants.CTX_ESP context.write
1234 1 254 context.dstack_write
5678 1 255 context.dstack_write
1 image context.save
image 2 context.restore
2 constants.CTX_TOS context.read
2 constants.CTX_NOS context.read
2 constants.CTX_DSP context.read
2 constants.CTX_LSP context.read
2 constants.CTX_ESP context.read
2 2 context.dstack_read
2 3 context.dstack_read
2 254 context.dstack_read
2 255 context.dstack_read
halt
