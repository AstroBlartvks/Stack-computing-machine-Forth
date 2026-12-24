#include "constants.fth"

variable used_pages 1026 allot

: set_ptbr ( ptbr -- )
    ptbr csr!
;

: free_page ( addr -- )
    6 >>

    dup 5 >>
    over 31 and
    swap

    used_pages +

    over over @ swap

    0x80000000 swap >> invert and swap ! drop drop
;


: allocate_page ( -- addr )
    0
    begin
        dup used_pages + @ 0xFFFFFFFF =
    while
        1 +
    repeat

    dup used_pages +
    0 >r
    begin
        dup @ r@ << 31 >> 0 <>
    while
        r> 1 + >r
    repeat

    dup @ 0x80000000 r@ >> or over !

    drop
    5 << r> + 6 <<
;


: init ( -- )
    0xFFFFFFFF used_pages !
    0xFFFFFFFF used_pages 1 + !

    2
    begin
        dup 1026 <
    while
        0 over used_pages + !
        1 +
    repeat
    drop
;