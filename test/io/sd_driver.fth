#include "../../os/drivers/sd.fth"

: check ( status -- )
    \ Останавливает тест при ошибке, код остаётся на вершине стека.
    \ Пример: sd.init check
    dup if halt then drop
;

dma.init check
1 1 spi.init check
13 1 spi.configure check
0xAA 1 spi.write check
1 spi.deselect check
sd.init check
sd.capacity 131072 <> if 104 halt then
sd.capacity sd.buffer_a sd.read_sector constants.EINVAL <> if 105 halt then
2 0 sd.read_sector constants.EINVAL <> if 106 halt then
0 3 spi.transfer constants.EINVAL <> if 107 halt then
sd.buffer_a sd.buffer_b 3 1 dma.copy constants.EINVAL <> if 108 halt then
2 sd.buffer_a sd.read_sector check
sd.buffer_a 14 + @ 16 >> 0x53EF <> if 101 halt then
sd.buffer_a sd.buffer_b 512 1 dma.copy check
1 dma.wait check
sd.buffer_b 14 + @ 16 >> 0x53EF <> if 102 halt then
0x12345678 sd.buffer_b !
\ Запускать только на временной копии образа.
123 sd.buffer_b sd.write_sector check
123 sd.buffer_a sd.read_sector check
sd.buffer_a @ 0x12345678 <> if 103 halt then
0x600D halt
