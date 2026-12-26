struct PgTBL
    cell addr
    cell level
endstruct

struct Record
    byte tag
    byte flags
    half count
    PgTBL table
    cell data[3]
endstruct

PgTBL first
PgTBL second
Record rec

: get_pte ( ptr index -- pte )
    swap assign PgTBL pgtbl
    pgtbl.addr @ + @
;

: set_level ( level ptr -- )
    assign PgTBL p
    p.level !
;

: check_nested ( ptr -- value )
    assign PgTBL p
    second 5 get_pte p.level @ +
;

: fill_record ( ptr -- )
    assign Record r
    10 r.tag c!
    20 r.flags c!
    1337 r.count w!
    77 r.data[2] !
    0x1000 r.table.addr !
;

0x1000 first.addr !
0x1040 second.addr !
42 0x1005 !
99 0x1045 !
3 first set_level

first 5 get_pte . cr
second 5 get_pte . cr
first check_nested . cr
first PgTBL.level @ . cr
rec fill_record
rec.tag c@ . cr
rec.flags c@ . cr
rec.count w@ . cr
rec.data[2] @ . cr
rec.table 5 get_pte . cr
rec.table.addr cell@ . cr
halt
