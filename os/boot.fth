#include "constants.fth"

#define KERNEL_BASE 0x00001000
#define BOOT_MAGIC  0x464F5254

variable kernel_size
variable kernel_entry
variable kernel_checksum

\ Инициализация

: init ( -- )
    \ Инициализирует загрузчик и отключает прерывания.
    \ Пример: init
;

: init_memory ( -- )
    \ Подготавливает SDRAM к работе.
    \ Пример: init_memory
;

\ Работа с UART

: read_byte ( -- byte )
    \ Ожидает и принимает один байт.
    \ Пример: read_byte
;

: read_word ( -- word )
    \ Принимает 32-битное слово из четырёх байтов.
    \ Пример: read_word
;

: write_byte ( byte -- )
    \ Отправляет один байт через UART.
    \ Пример: 65 write_byte
;

\ Загрузка ядра

: read_header ( -- success )
    \ Принимает заголовок образа ядра.
    \ Пример: read_header
;

: validate_header ( -- success )
    \ Проверяет размер образа и адрес точки входа.
    \ Пример: validate_header
;

: load_kernel ( -- success )
    \ Загружает образ ядра в SDRAM.
    \ Пример: load_kernel
;

: checksum ( addr size -- value )
    \ Вычисляет контрольную сумму области памяти.
    \ Пример: KERNEL_BASE kernel_size @ checksum
;

: verify_kernel ( -- success )
    \ Проверяет целостность загруженного ядра.
    \ Пример: verify_kernel
;

\ Управление загрузкой

: boot_error ( code -- )
    \ Сообщает об ошибке загрузки через UART.
    \ Пример: 1 boot_error
;

: jump_to_kernel ( -- )
    \ Передаёт управление точке входа ядра.
    \ Пример: jump_to_kernel
;

: boot ( -- )
    \ Управляет последовательностью загрузки ядра.
    \ Пример: boot
;

init
boot
halt
