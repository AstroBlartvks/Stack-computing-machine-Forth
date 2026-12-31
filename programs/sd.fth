#include "../os/drivers/sd.fth"

: check ( status -- )
    \ Выводит ошибку и останавливает пример.
    \ Пример: sd.init check
    dup if ." SD error " . cr halt then
    drop
;

dma.init check
sd.init check
." Sectors: " sd.capacity . cr

2 sd.buffer_a sd.read_sector check
sd.buffer_a 14 + @ 16 >> 0x53EF = if
    ." ext2 magic: 0xEF53" cr
else
    ." No ext magic at offset 1080" cr
then
halt
