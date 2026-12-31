#include "../constants.fth"
#include "spi.fth"
#include "dma.fth"

#define PORT        0
#define SECTOR_SIZE 512
#define INIT_DIV    63
#define RUN_DIV     1
#define DATA_TOKEN  0xFE
#define MAX_POLLS   32768

\ Два непрерывных буфера в образе ядра. По 256 слов в каждом.
variable buffer_a 255 allot
variable buffer_b 255 allot
variable groups
variable ready
variable error
variable arg
variable index
variable check
variable target

: record ( status -- )
    \ Сохраняет первую ошибку обмена.
    \ Пример: constants.EIO sd.record
    error @ if drop exit then
    error !
;

: send ( byte -- )
    \ Отправляет байт команды, пока нет ошибки.
    \ Пример: 255 sd.send
    error @ if drop exit then
    255 and PORT spi.write record
;

: recv ( -- byte )
    \ Читает байт. При ошибке записывает код и возвращает FF.
    \ Пример: sd.recv
    error @ if 255 exit then
    PORT spi.read dup 0 < if record 255 then
;

: response ( count -- byte )
    \ Пропускает FF до ответа карты или таймаута.
    \ Пример: 10 sd.response
    begin dup while
        recv dup 255 <> if swap drop exit then
        drop
        error @ if drop 255 exit then
        1 -
    repeat
    drop constants.ETIMEDOUT record 255
;

: command ( cmd argument crc -- r1 )
    \ Выбирает карту, отправляет команду и получает R1. CS остаётся низким.
    \ Пример: 17 2 1 sd.command
    check !
    arg !
    index !
    error @ if 255 exit then
    PORT spi.select record
    255 send
    index @ 64 or send
    arg @ 24 >> send
    arg @ 16 >> send
    arg @ 8 >> send
    arg @ send
    check @ send
    10 response
;

: expect ( actual expected -- )
    \ Проверяет ответ. Старую ошибку не заменяет.
    \ Пример: sd.recv 0 sd.expect
    <> if constants.EIO record then
;

: release ( -- )
    \ Отпускает CS и выдаёт ещё восемь тактов.
    \ Пример: sd.release
    PORT spi.deselect record
    255 PORT spi.write record
;

: power_up ( -- )
    \ Повторяет CMD55 и ACMD41 до выхода из IDLE.
    \ Пример: sd.power_up
    1024
    begin dup while
        55 0 1 command
        dup 0 <> swap 1 <> and if constants.EIO record then
        release
        error @ if drop exit then

        41 0x40000000 1 command
        release
        dup 0= if drop drop exit then
        1 expect
        error @ if drop exit then
        1 -
    repeat
    drop constants.ETIMEDOUT record
;

: capacity ( -- sectors )
    \ Возвращает число секторов по 512 байт, до инициализации возвращает 0.
    \ Пример: sd.capacity . cr
    ready @ if groups @ 10 << else 0 then
;

: read_csd ( -- )
    \ Читает C_SIZE из байтов 7..9 регистра CSD версии 2.
    \ Пример: sd.read_csd
    9 0 1 command 0 expect
    MAX_POLLS response DATA_TOKEN expect
    recv 6 >> 1 expect
    6 begin dup while recv drop 1 - repeat drop

    recv 63 and 8 << recv or 8 << recv or
    1 + dup groups !
    0x400000 = if constants.ENODEV record then

    8 begin dup while recv drop 1 - repeat drop
    release
;

: init ( -- status )
    \ Инициализирует SDHC на SPI0 после dma.init. Возвращает 0 при успехе.
    \ Пример: sd.init
    PORT dma.available dup if exit then drop
    0 ready !
    0 error !
    INIT_DIV PORT spi.init dup if exit then drop

    7 PORT spi.configure record
    10 PORT spi.dummy record
    PORT spi.wait_idle record
    PORT spi.deselect record
    0 0 0x95 command 1 expect
    release
    error @ if error @ exit then

    8 0x1AA 0x87 command 1 expect
    recv 0 expect
    recv 0 expect
    recv 1 expect
    recv 0xAA expect
    release
    error @ if error @ exit then

    power_up
    error @ if error @ exit then

    58 0 1 command 0 expect
    recv 0xC0 and 0xC0 <> if constants.ENODEV record then
    recv drop recv drop recv drop
    release
    error @ if error @ exit then

    read_csd
    error @ if error @ exit then
    RUN_DIV PORT spi.set_divider dup 0= if 1 ready ! then
;

: prepare ( lba pa -- status )
    \ Проверяет буфер и доступность карты перед командой.
    \ Пример: 2 sd.buffer_a sd.prepare
    target !
    arg !
    ready @ 0= if constants.ENODEV exit then
    arg @ 10 >> groups @ >= if constants.EINVAL exit then
    target @ dma.in_ram 0= if constants.EINVAL exit then
    target @ constants.SDRAM_END 127 - > if constants.EINVAL exit then
    PORT dma.available dup if exit then drop
    0 error !
    0
;

: finish ( -- status )
    \ Завершает запрос. После сбоя требует повторной инициализации карты.
    \ Пример: sd.finish
    error @ 0= if release then
    error @ if
        0 ready !
        PORT spi.flush drop
    then
    error @
;

: read_sector ( lba pa -- status )
    \ Читает сектор в 128 слов SDRAM. Адрес буфера в словах.
    \ Пример: 2 sd.buffer_a sd.read_sector
    prepare dup if exit then drop
    17 arg @ 1 command 0 expect
    MAX_POLLS response DATA_TOKEN expect
    error @ if finish exit then

    SECTOR_SIZE PORT spi.dummy record
    error @ if finish exit then
    target @ SECTOR_SIZE PORT dma.receive record
    error @ if finish exit then
    PORT dma.wait record
    recv drop recv drop
    finish
;

: wait_ready ( -- )
    \ Ждёт снятия BUSY после записи блока.
    \ Пример: sd.wait_ready
    MAX_POLLS
    begin dup while
        recv 255 = if drop exit then
        1 -
    repeat
    drop constants.ETIMEDOUT record
;

: write_sector ( lba pa -- status )
    \ Записывает 512 байт, проверяет ответ и ждёт окончания BUSY.
    \ Пример: 100 sd.buffer_b sd.write_sector
    prepare dup if exit then drop
    24 arg @ 1 command 0 expect
    DATA_TOKEN send
    error @ if finish exit then

    5 PORT spi.configure record
    error @ if finish exit then
    target @ SECTOR_SIZE PORT dma.send record
    error @ if finish exit then
    PORT dma.wait record
    error @ if finish exit then
    PORT spi.select record

    \ В SPI после CMD0 проверка CRC данных выключена.
    255 send 255 send
    16 response 31 and 5 expect
    wait_ready
    finish
;
