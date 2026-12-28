#include "constants.fth"

#define CTX_NONE 0xFFFFFFFF

struct Context
    cell id
    cell owner
    cell saved
    cell buffer
    cell last_used
endstruct

variable ctx_bitmap
variable ctx_table 4 allot
variable ctx_ticks

: init ( -- )
    \ Сбрасывает таблицу и счётчик переключений. Банк 0 оставляет ядру.
    \ Пример: context.init
    1 ctx_bitmap !
    0 ctx_ticks !

    0
    begin
        dup constants.CTX_COUNT <
    while
        0 over ctx_table + !
        1 +
    repeat
    drop
;

: current ( -- id )
    \ Возвращает номер банка, выбранного в MCTX.
    \ Пример: context.current . cr
    constants.MCTX @
;

: select ( id -- )
    \ Записывает номер банка в MCTX.
    \ Пример: 2 context.select
    constants.MCTX !
;

: read ( id reg -- value )
    \ Читает слово по смещению reg в банке id.
    \ Пример: 2 constants.CTX_PC context.read . cr
    swap constants.CTX_SHIFT << + constants.CTX_ADDR !
    constants.CTX_DATA @
;

: write ( value id reg -- )
    \ Записывает value по смещению reg в банке id.
    \ Пример: 4096 2 constants.CTX_PC context.write
    swap constants.CTX_SHIFT << + constants.CTX_ADDR ! constants.CTX_DATA !
;

: clear ( id -- )
    \ Обнуляет регистры с 0 по 10. Память стеков не очищает.
    \ Пример: 2 context.clear
    0
    begin dup 11 < while
        2dup 0 rot rot write
        1 +
    repeat
    drop drop
;

: alloc ( -- id-or-NONE )
    \ Занимает первый свободный банк и возвращает его номер или CTX_NONE.
    \ Пример: context.alloc . cr
    1
    begin
        dup constants.CTX_COUNT <
    while
        1 over << ctx_bitmap @ and 0=
        if
            1 over << ctx_bitmap @ or ctx_bitmap !
            exit
        then
        1 +
    repeat
    drop CTX_NONE
;

: release ( id -- )
    \ Обнуляет регистры и освобождает банк в ctx_bitmap. Запись в ctx_table оставляет.
    \ Пример: 2 context.release
    dup 0= over constants.CTX_COUNT >= or
    if drop exit then

    dup clear 1 swap << invert ctx_bitmap @ and ctx_bitmap !
;

: find_free ( -- id )
    \ Возвращает номер свободного банка или CTX_NONE. Банк не занимает.
    \ Пример: context.find_free . cr
    1
    begin
        dup constants.CTX_COUNT <
    while
        1 over << ctx_bitmap @ and 0=
        if exit then

        1 +
    repeat

    drop CTX_NONE
;

\ Работа с аппаратными стеками

: dstack_read ( id index -- value )
    \ Читает ячейку стека данных по индексу от 0 до 255 без изменения DSP.
    \ Пример: 2 5 context.dstack_read . cr
    constants.CTX_DSTACK + read
;

: dstack_write ( value id index -- )
    \ Записывает значение в ячейку стека данных без изменения DSP.
    \ Пример: 42 2 5 context.dstack_write
    constants.CTX_DSTACK + write
;

: rstack_read ( id index -- value )
    \ Читает ячейку стека возвратов по индексу от 0 до 255 без изменения RSP.
    \ Пример: 2 10 context.rstack_read . cr
    constants.CTX_RSTACK + read
;

: rstack_write ( value id index -- )
    \ Записывает значение в ячейку стека возвратов без изменения RSP.
    \ Пример: 1337 2 10 context.rstack_write
    constants.CTX_RSTACK + write
;

: save_regs ( id buffer -- )
    \ Копирует 11 регистров банка в начало буфера.
    \ Пример: 2 buf context.save_regs
    0
    begin
        dup 11 <
    while
        >r

        over r@ read
        over r@ + !

        r> 1 +
    repeat
    drop drop drop
;

: restore_regs ( buffer id -- )
    \ Загружает 11 регистров из начала буфера в указанный банк.
    \ Пример: buf 2 context.restore_regs
    0
    begin
        dup 11 <
    while
        >r

        over r@ + @
        over r@ write

        r> 1 +
    repeat
    drop drop drop
;

: save_stacks ( id buffer -- )
    \ Копирует оба стека в буфер, начиная со смещения 16 слов.
    \ Пример: 2 buf context.save_stacks
    constants.CTX_DSTACK
    begin
        dup constants.CTX_WORDS <
    while
        >r

        over r@ read
        over r@ + !

        r> 1 +
    repeat
    drop drop drop
;

: restore_stacks ( buffer id -- )
    \ Восстанавливает оба стека из буфера. Регистры DSP и RSP не меняет.
    \ Пример: buf 2 context.restore_stacks
    constants.CTX_DSTACK
    begin
        dup constants.CTX_WORDS <
    while
        >r

        over r@ + @
        over r@ write

        r> 1 +
    repeat
    drop drop drop
;

: save ( id buffer -- success )
    \ Сохраняет регистры и оба стека в буфер на 528 слов. Банк остаётся занят.
    \ Пример: 2 buf context.save if ." saved" then
    over 0 <=
    if drop drop 0 exit then

    over constants.CTX_COUNT >=
    if drop drop 0 exit then

    dup 0=
    if drop drop 0 exit then

    2dup save_regs
    save_stacks

    constants.CTX_ERROR @ 0=
;

: restore ( buffer id -- success )
    \ Восстанавливает стеки и регистры из буфера в указанный банк. Возвращает флаг успеха.
    \ Пример: buf 2 context.restore if ." restored" then
    dup 0 <=
    if drop drop 0 exit then

    dup constants.CTX_COUNT >=
    if drop drop 0 exit then

    over 0=
    if drop drop 0 exit then

    2dup restore_stacks
    restore_regs

    constants.CTX_ERROR @ 0=
;

\ Управление резидентностью контекста

variable victim_id
variable victim_time

: find_victim ( -- id )
    \ Ищет банк с буфером, который дольше всех не выбирали. Пропускает текущий банк и ядро.
    \ Пример: context.find_victim . cr
    CTX_NONE victim_id !
    0x7FFFFFFF victim_time !

    1
    begin
        dup constants.CTX_COUNT <
    while
        dup current <> if
            dup ctx_table + @

            dup if
                assign Context candidate

                candidate.buffer @ 0 <> if
                    candidate.last_used @ victim_time @ < if
                        candidate.last_used @ victim_time !
                        dup victim_id !
                    then
                then
            else
                drop
            then
        then

        1 +
    repeat

    drop victim_id @
;

: unload ( ctx -- success )
    \ Сохраняет контекст в его буфер и освобождает банк. Текущий банк выгрузить нельзя.
    \ Пример: ctx_a context.unload if ." unloaded" then
    dup 0= if drop 0 exit then

    assign Context c

    c.id @ CTX_NONE = if 1 exit then

    c.id @ 0 <= if 0 exit then
    c.id @ constants.CTX_COUNT >= if 0 exit then

    c.id @ current = if 0 exit then
    c.buffer @ 0= if 0 exit then

    c.id @ ctx_table + @ c <> if 0 exit then

    c.id @ c.buffer @ save
    0= if 0 exit then

    1 c.saved !

    0 c.id @ ctx_table + !
    c.id @ release

    CTX_NONE c.id !

    1
;

: load ( ctx -- success )
    \ Проверяет банк контекста или загружает его из буфера. При нехватке банков вытесняет другой контекст.
    \ Пример: ctx_a context.load if ." loaded" then
    dup 0= if drop 0 exit then

    assign Context c

    c.id @ CTX_NONE <> if
        c.id @ 0 <= if 0 exit then
        c.id @ constants.CTX_COUNT >= if 0 exit then

        c.id @ ctx_table + @ c =
        exit
    then

    c.saved @ 0= if 0 exit then
    c.buffer @ 0= if 0 exit then

    find_free CTX_NONE = if
        find_victim

        dup CTX_NONE = if
            drop 0 exit
        then

        ctx_table + @ unload
        0= if 0 exit then
    then

    alloc

    dup CTX_NONE = if
        drop 0 exit
    then

    c.buffer @ over restore
    0= if
        release
        0 exit
    then

    dup c.id !

    ctx_table +
    c swap !

    0 c.saved !

    1
;

: switch_to ( ctx -- success )
    \ Выбирает контекст для выполнения. При необходимости загружает его из RAM.
    \ Пример: ctx_b context.switch_to drop

    dup ensure_resident

    dup CTX_NONE = if
        drop drop 0 exit
    then

    swap assign Context next

    ctx_ticks @ 1 +
    dup ctx_ticks !
    next.last_used !

    select

    1
;

: ensure_resident ( ctx -- id-or-NONE )
    \ Возвращает банк контекста. Если он выгружен, восстанавливает его из RAM.
    \ Пример: ctx_a context.ensure_resident . cr

    dup 0= if drop CTX_NONE exit then

    dup load 0= if
        drop CTX_NONE exit
    then

    assign Context c
    c.id @
;

: current_ctx ( -- ctx-or-0 )
    \ Возвращает указатель на контекст выбранного банка.
    \ Пример: context.current_ctx . cr

    current ctx_table + @
;

: is_resident ( ctx -- flag )
    \ Проверяет, занимает ли контекст аппаратный банк.
    \ Пример: ctx_a context.is_resident . cr

    dup 0= if exit then

    assign Context c

    c.id @ CTX_NONE = if 0 exit then
    c.id @ 0 <= if 0 exit then
    c.id @ constants.CTX_COUNT >= if 0 exit then

    c.id @ ctx_table + @ c =
;
