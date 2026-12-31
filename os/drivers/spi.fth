#include "../constants.fth"

#define CTRL     0
#define DIVIDER  1
#define DATA     2
#define STATUS   3
#define DUMMY    4
#define TX_READY 1
#define RX_VALID 2
#define IDLE     4
#define LOCKED   8
#define FLUSH    16
#define POLLS    4096

: valid ( port -- flag )
    \ Проверяет номер порта. 0 для SD, 1 для экрана.
    \ Пример: 0 spi.valid
    dup 0= swap 1 = or
;

: base ( port -- reg )
    \ Возвращает адрес регистров проверенного порта.
    \ Пример: 0 spi.base
    constants.IO_STRIDE * constants.SPI_BASE +
;

: wait_flag ( mask reg -- status )
    \ Ждёт флаг состояния. При захвате порта DMA возвращает EBUSY.
    \ Пример: spi.IDLE 0 spi.base spi.wait_flag
    POLLS
    begin dup while
        >r
        dup STATUS + @
        dup LOCKED and if
            drop drop drop r> drop constants.EBUSY exit
        then
        >r over r> and if
            drop drop r> drop 0 exit
        then
        r> 1 -
    repeat
    drop drop drop constants.ETIMEDOUT
;

: wait_idle ( port -- status )
    \ Ждёт окончания передачи последнего бита.
    \ Пример: 0 spi.wait_idle
    dup valid 0= if drop constants.EINVAL exit then
    base IDLE swap wait_flag
;

: flush ( port -- status )
    \ Сбрасывает очереди и настройки порта. Затем вызови init.
    \ Пример: 0 spi.flush
    dup valid 0= if drop constants.EINVAL exit then
    base dup STATUS + @ LOCKED and if drop constants.EBUSY exit then
    FLUSH swap ! 0
;

: configure ( flags port -- status )
    \ Меняет CS, DC и режим приёма только между передачами.
    \ Пример: 13 1 spi.configure
    dup wait_idle dup if >r drop drop r> exit then drop
    base swap 15 and swap ! 0
;

: select ( port -- status )
    \ Опускает CS и включает приём.
    \ Пример: 0 spi.select
    1 swap configure
;

: deselect ( port -- status )
    \ Поднимает CS и оставляет порт включённым.
    \ Пример: 0 spi.deselect
    3 swap configure
;

: set_divider ( div port -- status )
    \ Задаёт SCK = clk / (2 * (div + 1)).
    \ Пример: 63 0 spi.set_divider
    over 0xFFFF0000 and if drop drop constants.EINVAL exit then
    dup wait_idle dup if >r drop drop r> exit then drop
    base DIVIDER + ! 0
;

: init ( div port -- status )
    \ Сбрасывает порт, задаёт делитель и поднимает CS.
    \ Пример: 63 0 spi.init
    over 0xFFFF0000 and if drop drop constants.EINVAL exit then
    dup flush dup if >r drop drop r> exit then drop
    dup >r set_divider dup if r> drop exit then drop
    r> deselect
;

: transfer ( byte port -- rx )
    \ Обменивает байт. Возвращает 0..255 или отрицательную ошибку.
    \ Пример: 255 0 spi.transfer
    dup wait_idle dup if >r drop drop r> exit then drop
    base
    dup @ 5 and 1 <> if drop drop constants.EINVAL exit then
    dup STATUS + @ RX_VALID and if drop drop constants.EBUSY exit then
    dup >r DATA + !
    RX_VALID r@ wait_flag dup if r> drop exit then drop
    r> DATA + @
;

: read ( port -- rx )
    \ Передаёт FF и принимает один байт.
    \ Пример: 0 spi.read
    255 swap transfer
;

: write ( byte port -- status )
    \ Передаёт байт и отбрасывает встречный ответ.
    \ Пример: 64 0 spi.write
    dup valid 0= if drop drop constants.EINVAL exit then
    dup base @ 4 and if
        dup wait_idle dup if >r drop drop r> exit then drop
        dup base @ 1 and 0= if drop drop constants.EINVAL exit then
        dup >r base DATA + !
        r> wait_idle exit
    then
    transfer dup 0 < if exit then drop 0
;

: dummy ( bytes port -- status )
    \ Запускает автоматическую передачу FF. Приёмник должен освобождать FIFO.
    \ Пример: 512 0 spi.dummy
    over 0 <= if drop drop constants.EINVAL exit then
    dup wait_idle dup if >r drop drop r> exit then drop
    base dup @ 1 and 0= if drop drop constants.EINVAL exit then
    DUMMY + ! 0
;
