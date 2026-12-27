variable cp_ka

: clear_page ( addr -- )
    6 >>
    dup 1 + 6 << swap 6 <<
    begin
        over over >
    while
        dup 0x00000000 swap !
        1 +
    repeat
    drop drop
;

: transfer ( i j -- )
    swap @ swap !
;

: increment ( i j -- i j )
    cp_ka @ 1 + cp_ka !
;

: copy_cell ( i j -- i j )
    2dup swap @ swap !
;
