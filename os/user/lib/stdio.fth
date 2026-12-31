static_string welcome "Добропожаловать в ForthAstroOS"

: printf ( ptrStr -- )
    begin
        dup @ 0 <>
    while
        dup @ emit
        1 +
    repeat
    drop
;
