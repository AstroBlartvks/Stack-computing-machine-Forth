#include "constants.fth"
#include "timer.fth"

#define KERNEL_BASE      0x00001000 \ Адрес загрузки ядра
#define BOOT_MAGIC       0x464F5254 \ Сигнатура FORT
#define KERNEL_MAX_WORDS 16384 \ Максимальный размер ядра в словах

#define BE_BAD_SIGNATURE   1
#define BE_BAD_SIZE_KERNEL 2
#define BE_BAD_ENTRY       3
#define BE_BAD_CHECKSUM    4
#define BE_BAD_MEMORY      5

#define BOOT_READY 0xAA
#define BOOT_OK    0x55

struct KernelStartBlock
    \ Структура стартового блока ядра
    cell magic \ Сигнатура образа
    cell kernel_size \ Размер ядра в словах
    cell kernel_entry \ Адрес первой инструкции
    cell kernel_checksum \ Контрольная сумма образа
endstruct

KernelStartBlock kernelStart
\ Инициализация

: boot_error ( code -- )
    \ Отправляет код ошибки через UART и останавливает процессор.
    \ Пример: 1 boot_error
    emit
    halt
;

: init ( -- )
    \ Подготавливает загрузчик и отключает прерывания таймера.
    \ Пример: init
    timer.disable

    0 kernelStart.magic !
    0 kernelStart.kernel_size !
    0 kernelStart.kernel_entry !
    0 kernelStart.kernel_checksum !
;

: init_memory ( -- )
    \ Проверяет доступность памяти перед загрузкой ядра.
    \ Пример: init_memory

    0xAAAAAAAA KERNEL_BASE !
    KERNEL_BASE @ 0xAAAAAAAA <> if
        BE_BAD_MEMORY boot_error
    then

    0x55555555 KERNEL_BASE !
    KERNEL_BASE @ 0x55555555 <> if
        BE_BAD_MEMORY boot_error
    then

    0 KERNEL_BASE !
;

\ Работа с UART

: read_byte ( -- byte )
    \ Ожидает и принимает один байт через UART.
    \ Пример: read_byte
    key
;

: write_byte ( byte -- )
    \ Отправляет младшие 8 бит через UART.
    \ Пример: 65 write_byte
    0xFF and emit
;

: read_word ( -- word )
    \ Принимает четыре байта UART и собирает 32-битное слово.
    \ Пример: read_word
    key
    8 << key or
    8 << key or
    8 << key or
;

\ Загрузка ядра

: read_header ( -- )
    \ Принимает заголовок образа ядра через UART.
    \ Пример: read_header
    read_word kernelStart.magic !
    read_word kernelStart.kernel_size !
    read_word kernelStart.kernel_entry !
    read_word kernelStart.kernel_checksum !
;

: validate_header ( -- )
    \ Проверяет сигнатуру, размер ядра и точку входа.
    \ Пример: validate_header

    kernelStart.magic @ BOOT_MAGIC <> if
        BE_BAD_SIGNATURE boot_error
    then

    kernelStart.kernel_size @ 0 <= if
        BE_BAD_SIZE_KERNEL boot_error
    then

    kernelStart.kernel_size @ KERNEL_MAX_WORDS > if
        BE_BAD_SIZE_KERNEL boot_error
    then

    kernelStart.kernel_entry @ KERNEL_BASE < if
        BE_BAD_ENTRY boot_error
    then

    kernelStart.kernel_entry @
    KERNEL_BASE kernelStart.kernel_size @ + >= if
        BE_BAD_ENTRY boot_error
    then
;

: load_kernel ( -- )
    \ Принимает ядро через UART и записывает его в SDRAM.
    \ Пример: load_kernel
    0
    begin
        dup kernelStart.kernel_size @ <
    while
        read_word over KERNEL_BASE + !
        1 +
    repeat
    drop
;

: checksum ( -- sum )
    \ Вычисляет сумму всех слов загруженного ядра.
    \ Пример: checksum
    0 0
    begin
        dup kernelStart.kernel_size @ <
    while
        dup KERNEL_BASE + @
        rot + swap
        1 +
    repeat
    drop
;

: verify_kernel ( -- success )
    \ Сравнивает вычисленную контрольную сумму с полученной.
    \ Пример: verify_kernel
    checksum kernelStart.kernel_checksum @ =
;

\ Управление загрузкой

: jump_to_kernel ( -- )
    \ Передаёт управление точке входа ядра.
    \ Пример: jump_to_kernel
    kernelStart.kernel_entry @ execute ( -- )
    halt
;

: boot ( -- )
    \ Принимает, проверяет и запускает образ ядра.
    \ Пример: boot
    init_memory

    BOOT_READY emit

    read_header
    validate_header
    load_kernel

    verify_kernel 0= if
        BE_BAD_CHECKSUM boot_error
    then

    BOOT_OK emit

    jump_to_kernel
;

init
boot
halt
