#include "../../os/trap.fth"

: user_task ( -- )
    \ Ждёт прерывания, пока канал копирует данные.
    \ Пример: ' user_task
    begin 0 drop again
;

: irq_test ( -- )
    \ Проверяет причину, подтверждение и сохранённый результат.
    \ Пример: ' irq_test mtvec csr!
    mcause csr@ constants.CAUSE_DMA <> if 201 halt then
    trap.dispatch
    dma.active @ if 202 halt then
    0 dma.base dma.STATUS + @ if 203 halt then
    0 dma.poll if 204 halt then
    0x6100 @ 0x12345678 <> if 205 halt then
    0x600D halt
;

dma.init if 206 halt then
0x12345678 0x6000 !
' irq_test mtvec csr!
' user_task mepc csr!
0x6000 0x6100 512 0 dma.copy if 207 halt then
dma.irq_mask mstatus csr!
mret
