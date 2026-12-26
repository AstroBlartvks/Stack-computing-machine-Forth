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

variable available

: count_free_pages ( -- n )
    available @
;

: frame_ok ( pa -- flag )
    dup constants.SDRAM_BASE >=
    over constants.SDRAM_END <= and
    swap 63 and 0= and
;

: bitmap_bit ( pa -- word mask )
    dup 11 >> used_pages + swap
    6 >> 31 and
    0x80000000 swap >>
;

: allocated ( pa -- flag )
    dup frame_ok 0= if drop 0 exit then
    bitmap_bit swap @ and 0 <>
;

: free_page ( pa -- )
    dup allocated 0= if drop exit then

    bitmap_bit invert over @ and swap !

    available @ 1 + available !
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

    available @ 1 - available !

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
    dup 6 >> if
        drop drop 0 exit
    then

    swap assign PgTBL pgtbl
    pgtbl.addr @ + @
;

: set_pte ( pte ptr index -- )
    dup 6 >> if
        drop drop drop exit
    then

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

    heap_reserve 0= if halt then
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

: ensure_slot ( va table shift -- slot-or-0 )
    >r
    over r@ >> 63 and +
    r> dup 6 = if drop swap drop exit then
    6 - swap                        

    dup @ 0= if
        >r
        allocate_page dup 0= if
            drop drop drop r> drop 0 exit
        then
        dup clear_page
        dup >r swap ensure_slot    
        dup 0= if
            r> free_page r> drop
        else
            r> constants.PTE_TABLE or r> !
        then
        exit
    then

    @ dup 3 and constants.PTE_TABLE <> if drop drop drop 0 exit then
    constants.PTE_PPN_MASK and
    dup table_ok 0= if drop drop drop 0 exit then
    swap ensure_slot
;

: walk_create ( root va -- pte_addr-or-0 )
    dup 30 >> if drop drop 0 exit then

    swap 
    
    dup 0= if drop drop 0 exit then

    PgTBL.addr @

    dup table_ok 0= if drop drop 0 exit then

    24 ensure_slot
    dup 0= if exit then
    dup @ dup 0= if drop exit then

    3 and 3 <> if drop 0 then
;

: flush_tlb ( -- )
    ptbr csr@ ptbr csr!
;

: map_page ( root va pa flags -- success )
    dup 6 >> over 28 and 0= or if drop drop drop drop 0 exit then

    over table_ok 0= if drop drop drop drop 0 exit then

    3 or 
    or >r dup 63 and if drop drop r> drop 0 exit then

    walk_create
    dup 0= 
    if 
        r> drop 
        exit 
    then
    dup @ 
    if 
        drop r> drop 0 
        exit 
    then

    r> swap !
    flush_tlb 1
;

: unmap_page ( root va -- success )
    dup 63 and if drop drop 0 exit then
    walk dup 0= if exit then
    0 swap !
    flush_tlb 1
;

: translate_address ( root va -- pa success )
    dup 63 and >r
    walk dup 0= if r> drop 0 exit then
    @ constants.PTE_PPN_MASK and
    dup table_ok 0= if drop r> drop 0 0 exit then
    r> + 1
;

: protect_page ( root va flags -- ok )
    dup 6 >> over 28 and 0= or if
        drop drop drop 0 exit
    then

    3 or >r

    dup 63 and if
        drop drop r> drop 0 exit
    then

    walk dup 0= if
        r> drop exit
    then

    dup @ constants.PTE_PPN_MASK and

    dup allocated 0= if
        drop drop r> drop 0 exit
    then

    r> or swap !

    flush_tlb
    1
;

#define DEMAND_START 0x00100000
#define DEMAND_END   0x00110000

PgTBL fault_root

: fault_stop ( -- )
    ." VM fault cause=" mcause csr@ .
    ."  va=" mtval csr@ .
    ."  pc=" mepc csr@ . cr halt
;

: handle_page_fault ( -- )
    mstatus csr@ constants.MSTATUS_MPP and if fault_stop then
    mcause csr@ dup 13 = swap 15 = or 0= if fault_stop then
    ptbr csr@ dup 63 and constants.PTBR_MULTI <> if drop fault_stop then
    constants.PTBR_BASE_MASK and fault_root.addr !

    mtval csr@
    dup DEMAND_START < over DEMAND_END >= or if drop fault_stop then
    constants.PAGE_BASE_MASK and
    fault_root swap                  \ root va
    over over walk if drop drop fault_stop then

    allocate_page dup 0= if drop drop drop fault_stop then
    dup clear_page
    dup >r constants.PTE_USER_RW map_page 0= if
        r> free_page fault_stop
    then
    r> drop
;

variable releasing

: visit_tables ( pa level -- ok )
    over allocated 0= if
        drop drop 0 exit
    then

    dup if
        >r

        dup 64 + swap

        begin
            over over >
        while
            dup @ dup if

                dup 63 and 1 <> if
                    drop drop drop
                    r> drop
                    0 exit
                then

                constants.PTE_PPN_MASK and

                r@ 1 - visit_tables 0= if
                    drop drop
                    r> drop
                    0 exit
                then

            else
                drop
            then

            1 +
        repeat

        drop 64 -
        r> drop

    else
        drop
    then

    releasing @ if
        free_page
    else
        drop
    then

    1
;

: destroy_page_table ( ptr -- ok )
    dup 0= if exit then

    dup PgTBL.addr @

    dup ptbr csr@
    constants.PTBR_BASE_MASK and = if
        drop drop 0 exit
    then

    0 releasing !

    dup 3 visit_tables 0= if
        drop drop 0 exit
    then

    1 releasing !

    3 visit_tables 0= if
        drop 0 exit
    then

    0 swap PgTBL.addr !

    flush_tlb
    1
;

variable cp_root
variable cp_right
variable cp_write
variable cp_va
variable cp_ka
variable cp_left
: cp_span ( -- count )
    64 cp_va @ 63 and -

    dup cp_left @ > if
        drop cp_left @
    then
;

: cp_page ( -- pa-or-0 )
    cp_root @ cp_va @ walk

    dup 0= if exit then

    @

    dup cp_right @ and cp_right @ <> if
        drop 0 exit
    then

    constants.PTE_PPN_MASK and

    dup allocated 0= if
        drop 0 exit
    then

    cp_va @ 63 and +
;

: cp_chunk ( pa n -- )
    begin
        dup
    while
        over cp_ka @

        cp_right @ 0x28 = if
            swap
        then

        swap @ swap !

        cp_ka @ 1 + cp_ka !

        1 -
        swap 1 + swap
    repeat

    drop drop
;

: cp_pass ( va ka n -- ok )
    cp_left !
    cp_ka !
    cp_va !

    begin
        cp_left @
    while
        cp_page dup 0= if exit then

        cp_write @ if
            cp_span cp_chunk
        else
            drop
        then

        cp_span

        dup cp_va @ + cp_va !
        cp_left @ swap - cp_left !
    repeat

    1
;

: copy_user ( root va ka n mask -- ok )
    cp_right !
    cp_left !
    cp_ka !
    cp_va !
    cp_root !

    cp_left @ 0= if 1 exit then

    cp_left @ 0 <
    cp_left @ 0x201000 > or if
        0 exit
    then

    cp_va @ 0 <
    cp_va @ 0x40000000 cp_left @ - > or if
        0 exit
    then

    cp_ka @ 0 <
    cp_ka @ constants.SDRAM_END 1 +
    cp_left @ - > or if
        0 exit
    then

    cp_va @ cp_ka @ cp_left @

    0 cp_write !

    cp_va @ cp_ka @ cp_left @
    cp_pass 0= if
        drop drop drop 0 exit
    then

    1 cp_write !
    cp_pass
;

: copy_to_user ( root va ka n -- ok )
    0x28 copy_user
;

: copy_from_user ( root va ka n -- ok )
    0x24 copy_user
;

variable rg_root
variable rg_va
variable rg_pa
variable rg_flags
variable rg_n
variable rg_i
: region_ok ( -- flag )
    rg_n @ 0 <=
    rg_n @ constants.SDRAM_PAGES > or if
        0 exit
    then

    rg_va @ 63 and if
        0 exit
    then

    rg_va @ 0 >=
    rg_va @ 0x40000000 rg_n @ 6 << - <= and
;

: region_at ( -- root va )
    rg_root @
    rg_va @ rg_i @ 6 << +
;

: empty_table ( pa -- flag )
    dup 64 + swap

    begin
        over over >
    while
        dup @ if
            drop drop 0 exit
        then

        1 +
    repeat

    drop drop
    1
;

: trim_path ( va table shift -- )
    dup 6 = if
        drop drop drop exit
    then

    >r

    over r@ >> 63 and +

    dup @ constants.PTE_PPN_MASK and

    dup allocated 0= if
        drop drop drop r> drop exit
    then

    r> 6 - >r

    swap r> swap >r

    over >r trim_path

    r> dup empty_table if
        0 r@ !
        free_page
    else
        drop
    then

    r> drop
;

: remove_prefix ( -- )
    begin
        rg_i @
    while
        rg_i @ 1 - rg_i !

        region_at unmap_page drop

        region_at swap
        PgTBL.addr @ 24 trim_path
    repeat
;

: map_region ( root va pa pages flags -- ok )
    rg_flags !
    rg_n !
    rg_pa !
    rg_va !
    rg_root !

    region_ok 0= if 0 exit then

    rg_pa @ frame_ok 0= if
        0 exit
    then

    rg_pa @
    constants.SDRAM_END 1 + rg_n @ 6 << - > if
        0 exit
    then

    0 rg_i !

    begin
        rg_i @ rg_n @ <
    while
        rg_pa @ rg_i @ 6 << +

        dup allocated 0= if
            drop remove_prefix 0 exit
        then

        >r
        region_at r> rg_flags @ map_page 0= if
            remove_prefix 0 exit
        then

        rg_i @ 1 + rg_i !
    repeat

    1
;

: unmap_region ( root va pages -- ok )
    rg_n !
    rg_va !
    rg_root !

    region_ok 0= if 0 exit then

    0 rg_i !

    begin
        rg_i @ rg_n @ <
    while
        region_at walk 0= if
            0 exit
        then

        rg_i @ 1 + rg_i !
    repeat

    remove_prefix
    1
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

    constants.SDRAM_PAGES available !

    root create_page_table drop
    other create_page_table drop

    ." root: " root.addr @ . cr
    ." other: " other.addr @ . cr

    heap_init
;