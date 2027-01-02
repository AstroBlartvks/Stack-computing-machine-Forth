#lang FORTH2

typedef fn {: cell ptr<byte> cell -- cell :} ReadFn

struct FileOps
    \ Описание: Таблица операций устройства.
    \ Пример: FileOps ops
    ReadFn read
        \ Описание: Обработчик чтения.
        \ Пример: ops.read @ execute
endstruct

FileOps ops
byte buffer[8]

: read_byte {: cell fd ptr<byte> buf cell count -- cell :}
    \ Описание: Записывает один байт при непустом буфере.
    \ Пример: 3 buffer as ptr<byte> 8 read_byte
    count 0= if 0 exit then
    65 buf !
    1
;

: vfs_read {: cell ptr<byte> cell -- cell :}
    \ Описание: Передаёт аргументы обработчику без переноса на LSP.
    \ Пример: 3 buffer as ptr<byte> 8 vfs_read
    ops.read @ execute
;

' read_byte ops.read !
3 buffer as ptr<byte> 8 vfs_read
0 buffer[] @
halt
