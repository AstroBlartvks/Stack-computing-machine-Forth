#include "../os/vm.fth"
usenamespace vm
variable errors
variable data

: check ( actual expected -- )
    <> if errors @ 1 + errors ! then
;

vm.init
0 errors !
allocate_page data !
root 0x01083100 data @ 0x2F map_page 1 check
root 0x01083105 translate_address 1 check data @ 5 + check
root 0x01083105 walk @ data @ 0x2F or check
root 0x01083100 data @ 0x27 map_page 0 check
root 0x01083101 unmap_page 0 check
root 0x01083100 unmap_page 1 check
root 0x01083100 unmap_page 0 check
root 0x01083105 translate_address 0 check 0 check
root 0x01083105 walk_create @ 0 check
root 0x01083100 data @ 0x27 map_page 1 check
root 0x01083100 data @ 0x2F map_page 0 check
root 0x01083100 walk @ data @ 0x27 or check
other 0x01083100 walk 0 check
root 0x40000000 walk_create 0 check
root 0x80 0xFFFF0000 0x2F map_page 0 check
root 0x81 data @ 0x2F map_page 0 check
root 0x80 data @ 1 + 0x2F map_page 0 check
root 0x80 data @ 0x40 map_page 0 check
0x102F other 1 set_pte
other 0x01000000 walk_create 0 check
0xFFFF0001 other 1 set_pte
other 0x01000000 walk_create 0 check
." errors=" errors @ . cr
halt
