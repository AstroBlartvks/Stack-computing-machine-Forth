#include "../constants.fth"

#define SRC         0
#define DST         1
#define LEN         2
#define CTRL        3
#define STATUS      4
#define REMAIN      5
#define ACK         6
#define ERROR       7
#define TIMEOUT     9
#define BUSY        1
#define PENDING     2
#define ABORT       1024
#define COPY        3
#define RX          67
#define TX          131
#define STALL_LIMIT 4000000

variable active 1 allot
variable result 1 allot
variable errors 1 allot

: valid ( ch -- flag )
    \ Проверяет номер канала.
    \ Пример: 0 dma.valid
    dup 0= swap 1 = or
;

: base ( ch -- reg )
    \ Возвращает базовый адрес проверенного канала.
    \ Пример: 0 dma.base
    constants.IO_STRIDE * constants.DMA_BASE +
;

: capture ( ch -- )
    \ Сохраняет результат до сброса IRQ. Вызывается из ядра.
    \ Пример: 0 dma.capture
    dup base STATUS + @ PENDING and 0= if drop exit then
    dup base ERROR + @
    2dup swap errors + !
    dup 0= if
        drop 0
    else
        dup 3 = if
            drop constants.ETIMEDOUT
        else
            drop constants.EIO
        then
    then
    over result + !
    1 over base ACK + !
    0 swap active + !
;

: handle_irq ( -- )
    \ Проверяет оба канала, у них общая причина прерывания.
    \ Пример: dma.handle_irq
    0 capture
    1 capture
;

: irq_mask ( -- mask )
    \ Разрешает IRQ DMA на время фоновой передачи.
    \ Пример: dma.irq_mask
    active @ active 1 + @ or if
        constants.MSTATUS_DMAIE constants.MSTATUS_MIE or
    else
        0
    then
;

: init ( -- status )
    \ Настраивает оба канала при старте ядра.
    \ Пример: dma.init
    0 base STATUS + @ 1 base STATUS + @ or BUSY and if
        constants.EBUSY exit
    then
    handle_irq
    STALL_LIMIT 0 base TIMEOUT + !
    STALL_LIMIT 1 base TIMEOUT + !
    0 active ! 0 active 1 + !
    0 result ! 0 result 1 + !
    0 errors ! 0 errors 1 + !
    0
;

: poll ( ch -- status )
    \ Возвращает EBUSY, пока канал занят. После завершения возвращает результат.
    \ Пример: 0 dma.poll
    dup valid 0= if drop constants.EINVAL exit then
    dup capture
    dup active + @ if drop constants.EBUSY exit then
    result + @
;

: wait ( ch -- status )
    \ Ждёт результат в M-режиме, где IRQ не доставляются.
    \ Пример: 0 dma.wait
    begin
        dup poll dup constants.EBUSY =
    while
        drop
    repeat
    swap drop
;

: abort ( ch -- status )
    \ Просит остановить канал и ждёт завершения текущего обращения к памяти.
    \ Пример: 0 dma.abort
    dup valid 0= if drop constants.EINVAL exit then
    ABORT over base CTRL + !
    wait
;

: available ( ch -- status )
    \ Проверяет, можно ли запускать новую передачу.
    \ Пример: 0 dma.available
    dup valid 0= if drop constants.EINVAL exit then
    dup active + @ swap base STATUS + @ or if constants.EBUSY exit then
    0
;

: in_ram ( pa -- flag )
    \ Проверяет физический адрес слова до перевода в байты.
    \ Пример: 20480 dma.in_ram
    dup constants.SDRAM_BASE >= swap constants.SDRAM_END <= and
;

struct Transfer
    cell src
    cell dst
    cell bytes
    cell ctrl
    cell channel
endstruct

Transfer request

: submit ( -- status )
    \ Программирует подготовленный запрос из M-режима.
    \ Пример: dma.submit
    request.channel @ available dup if exit then drop
    request.ctrl @ dup COPY <> over RX <> and swap TX <> and if
        constants.EINVAL exit
    then
    request.bytes @ 0 <= if constants.EINVAL exit then
    request.bytes @ constants.SDRAM_BYTES > if constants.EINVAL exit then

    request.ctrl @ RX <> if
        request.src @ in_ram 0= if constants.EINVAL exit then
    then
    request.ctrl @ TX <> if
        request.dst @ in_ram 0= if constants.EINVAL exit then
        request.bytes @ 3 and if constants.EINVAL exit then
    then

    request.channel @ ( as ch )
    1 over active + !
    0 over errors + !
    base ( as reg )
    request.src @ 2 << over SRC + !
    request.dst @ 2 << over DST + !
    request.bytes @ over LEN + !
    request.ctrl @ swap CTRL + !
    0
;

: copy ( src dst bytes ch -- status )
    \ Асинхронно копирует целые слова SDRAM.
    \ Пример: 20480 20736 512 0 dma.copy
    request.channel !
    request.bytes !
    request.dst !
    request.src !
    COPY request.ctrl !
    submit
;

: receive ( dst bytes ch -- status )
    \ Переносит данные SPI в SDRAM.
    \ Пример: 20480 512 0 dma.receive
    request.channel !
    request.bytes !
    request.dst !
    0 request.src !
    RX request.ctrl !
    submit
;

: send ( src bytes ch -- status )
    \ Передаёт данные из SDRAM в TX FIFO.
    \ Пример: 20480 512 1 dma.send
    request.channel !
    request.bytes !
    request.src !
    0 request.dst !
    TX request.ctrl !
    submit
;
