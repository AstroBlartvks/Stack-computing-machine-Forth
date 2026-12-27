\ Индекс i и накопленная сумма S.
: sum10 ( -- total )
    0 0
    begin
        dup 10 <
    while
        swap over + swap 1 +
    repeat
    drop
;

\ Верхняя граница не задаёт точное число итераций.
variable used_pages 1026 allot
: find_word ( -- index )
    0
    begin
        dup used_pages + @ 0xFFFFFFFF =
    while
        1 +
        dup 1026 = if drop 0 exit then
    repeat
;

: countdown ( -- )
    64
    begin
        dup 0 >
    while
        1 -
    repeat
    drop
;
