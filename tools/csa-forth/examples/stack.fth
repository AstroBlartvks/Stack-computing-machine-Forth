struct Block
    cell block_size
    cell flags
    cell next
endstruct

: init_tail ( next size ptr -- ptr )
    assign Block tail
    tail.block_size !
    tail.next !
    0 tail.flags !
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

: return_example ( x y -- z )
    >r
    1 +
    r> +
;
