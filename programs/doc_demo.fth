#include "../os/vm.fth"
usenamespace vm

variable frame
variable buf

vm.init
allocate_page dup 0= if halt then
dup frame ! clear_page

root 0x4000 frame @ 0x2F map_page 0= if
    frame @ free_page halt
then

1337 buf !
root 0x4005 buf 1 copy_to_user . cr
root 0x4000 0x27 protect_page . cr
root 0x4005 buf 1 copy_to_user . cr
0 buf !
root 0x4005 buf 1 copy_from_user . cr
buf @ . cr

root 0x4000 1 unmap_region if
    frame @ free_page
then
count_free_pages . cr
halt