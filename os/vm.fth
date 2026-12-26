#include "constants.fth"

variable used_pages 1026 allot
variable using_pt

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
        dup 1026 = if drop 0 exit then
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

: copy_page ( addr_from addr_to -- )
    6 >> 6 << swap 6 >> 6 <<

    >r 64 \\ addr_to 64
    begin 
        dup 0 >
    while
        1 -
        over over +
        over r@ + @ swap !
    repeat

    drop drop
    r> drop
;

: set_ptbr ( ptbr -- )
    ptbr csr!
;

struct PgTBL
    cell addr
    cell level
endstruct

: create_page_table ( ptr -- ptr )
    assign PgTBL pgtbl

    allocate_page dup 0= if exit then
    pgtbl.addr !
    pgtbl.addr @ clear_page
    0 pgtbl.level !

    pgtbl
;

: get_pte ( ptr index -- pte )
    swap
    assign PgTBL pgtbl
    pgtbl.addr @ + @
;

: set_pte ( pte ptr index -- )
    swap assign PgTBL pgtbl
    pgtbl.addr @ + !
;

: get_level ( ptr -- level )
    assign PgTBL pgtbl
    pgtbl.level @
;

: set_level ( level ptr -- )
    assign PgTBL pgtbl
    pgtbl.level !
;

struct Block
    cell block_size
    cell flags
    cell next
endstruct

#define BLOCK_FREE 0
#define BLOCK_USED 1

: align_size ( size -- aligned )
    3 + 0xFFFFFFFC and
;

struct Heap
    cell heap_size
    cell free_size
    cell heap_head 
endstruct

Heap heap

: capacity ( -- bytes )
    constants.PAGE_BYTES Block.size -
;

: heap_reserve ( -- block-or-0 )
    allocate_page dup 0= if exit then

    2 <<
    assign Block b

    capacity b.block_size !
    BLOCK_FREE b.flags !

    heap.heap_head @ b.next !
    b heap.heap_head !

    heap.heap_size @ constants.PAGE_BYTES +
    heap.heap_size !

    heap.free_size @ capacity +
    heap.free_size !

    b
;

: heap_init ( -- )
    0 heap.heap_size !
    0 heap.free_size !
    0 heap.heap_head !

    heap_reserve drop
;

: init_tail ( next size ptr -- ptr )
    assign Block tail

    tail.block_size !
    tail.next !
    BLOCK_FREE tail.flags !

    tail
;

: split_tail ( size ptr -- )
    assign Block b

    dup b + Block.size +

    swap b.block_size @ swap -
    Block.size -

    b.next @ swap rot
    init_tail b.next !
;

: take_block ( size ptr -- data )
    assign Block b

    b.block_size @ over -
    Block.size 4 + >= if

        dup b split_tail
        b.block_size !

        heap.free_size @ Block.size -
        heap.free_size !
    else
        drop
    then

    BLOCK_USED b.flags !

    heap.free_size @ b.block_size @ -
    heap.free_size !

    b Block.size +
;

: malloc ( size -- ptr-or-0 )
    dup 0 <= over capacity > or
    if
        drop 0 exit
    then

    align_size

    heap.heap_head @

    begin dup while

        dup Block.flags @ BLOCK_FREE = if

            over over Block.block_size @ <= if
                take_block exit
            then

        then

        Block.next @
    repeat

    drop

    heap_reserve dup 0= if
        drop drop 0 exit
    then

    take_block
;

: merge_pair ( ptr -- merged )
    assign Block b

    b.flags @ BLOCK_FREE <> if 0 exit then

    b.next @ dup 0= if exit then

    dup b Block.size + b.block_size @ + <>
    if drop 0 exit then

    dup 8 >> b 8 >> <>
    if drop 0 exit then

    dup Block.flags @ BLOCK_FREE <>
    if drop 0 exit then

    dup Block.block_size @
    Block.size +
    b.block_size @ +
    b.block_size !

    Block.next @ b.next !

    heap.free_size @ Block.size +
    heap.free_size !

    1
;

: merge_blocks ( -- )
    heap.heap_head @

    begin dup while
        dup merge_pair 0= if
            Block.next @
        then
    repeat

    drop
;

: free ( ptr -- )
    dup 0= if drop exit then

    Block.size -
    assign Block b

    b.flags @ BLOCK_FREE = if exit then

    BLOCK_FREE b.flags !

    heap.free_size @ b.block_size @ +
    heap.free_size !

    merge_blocks
;

: table_ok ( pa -- flag )
    dup 0 >
    over constants.SDRAM_END <= and

    swap constants.PAGE_OFFSET_MASK
    and 0= and
;

: walk ( root_ptr va -- pte_addr-or-0 )
    dup 30 >> if drop drop 0 exit then

    swap dup 0= if drop drop 0 exit then
    PgTBL.addr @

    24 >r

    begin r@ 6 > while

        dup table_ok 0= if
            r> drop drop drop 0 exit
        then

        over r@ >> 63 and + @

        dup 3 and constants.PTE_TABLE <> if
            r> drop drop drop 0 exit
        then

        constants.PTE_PPN_MASK and

        r> 6 - >r
    repeat

    r> drop

    dup table_ok 0= if
        drop drop 0 exit
    then

    swap 6 >> 63 and +

    dup @ 3 and 3 <> if
        drop 0
    then
;

: walk_create ( root va -- pte_addr-or-0 )
;

: map_page ( root va pa flags -- success )
;

: unmap_page ( root va -- success )
;

: translate_address ( root va -- pa success )
;

: handle_page_fault ( -- )
;

PgTBL root
PgTBL other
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

    root create_page_table drop
    other create_page_table drop

    ." root: " root.addr @ . cr
    ." other: " other.addr @ . cr

    heap_init
;