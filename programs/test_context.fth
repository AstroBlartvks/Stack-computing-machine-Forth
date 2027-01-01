#include "../os/context.fth"

context.init

context.alloc . cr
context.alloc . cr
context.alloc . cr
context.alloc . cr

2 context.release

context.alloc . cr

1337 2 constants.CTX_PC context.write
2 constants.CTX_PC context.read . cr

3 context.select
context.current . cr

halt
