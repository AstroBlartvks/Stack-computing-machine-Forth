#include "constants.fth"

#define CTX_NONE 0xFFFFFFFF \ Обозначает отсутствие аппаратного банка.

struct Context
    \ Связывает контекст с аппаратным банком и копией в памяти.
    cell id \ Номер банка или CTX_NONE после выгрузки
    cell owner \ Владелец контекста
    cell saved \ Признак сохранённой копии в памяти
    cell buffer \ Словный адрес буфера на 528 слов
    cell last_used \ Номер последнего переключения на этот контекст
endstruct

variable ctx_bitmap \ Маска занятых банков. Бит 0 закреплён за ядром.
variable ctx_table 4 allot \ Указатели на контексты по номерам банков. Ноль означает пустую запись.
variable ctx_ticks \ Счётчик успешных переключений для выбора банка на выгрузку.

: init ( -- )
    \ Сбрасывает таблицу и счётчик переключений. Резервирует банк 0 для ядра.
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
    \ Возвращает номер пользовательского банка из MCTX.
    \ Пример: context.current . cr
    constants.MCTX @
;

: select ( id -- )
    \ Выбирает банк 1, 2 или 3 для пользовательского режима. Ядро работает в банке 0.
    \ Пример: id context.select
    constants.MCTX !
;

: read ( id reg -- value )
    \ Читает слово по смещению reg в банке id. При ошибке возвращает 0 и устанавливает CTX_ERROR.
    \ Пример: id constants.CTX_PC context.read . cr
    swap constants.CTX_SHIFT << + constants.CTX_ADDR !
    constants.CTX_DATA @
;

: write ( value id reg -- )
    \ Пишет слово по смещению reg в банке id. При ошибке доступа аппаратура ставит CTX_ERROR.
    \ Пример: resume_pc id constants.CTX_PC context.write
    swap constants.CTX_SHIFT << + constants.CTX_ADDR ! constants.CTX_DATA !
;

: drop_tos ( id -- )
    \ Удаляет верхнюю ячейку стека пользовательского контекста.
    \ Пример: 2 drop_tos
    dup 0 <= over constants.CTX_COUNT >= or
    if drop exit then

    dup constants.CTX_DSP read
    dup 0= if
        drop drop exit
    then
    >r
    r@ 1 > if
        dup constants.CTX_NOS read
    else 0 then

    over constants.CTX_TOS write
    r@ 2 > if
        dup r@ 1 - constants.CTX_DSTACK + read
    else 0 then
    over constants.CTX_NOS write
    r> 1 - swap constants.CTX_DSP write
;

: clear ( id -- )
    \ Обнуляет регистры банка с 0 по 12, сохраняя содержимое памяти стеков.
    \ Пример: id context.clear
    0
    begin dup 11 < while
        2dup 0 rot rot write
        1 +
    repeat
    drop
    256 over constants.CTX_LSP write
    0 swap constants.CTX_ESP write
;

: alloc ( -- id-or-CTX_NONE )
    \ Занимает первый свободный пользовательский банк. Если свободных банков нет, возвращает CTX_NONE.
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
    \ Обнуляет регистры и снимает бит занятости банка. Сохраняет запись в ctx_table.
    \ Пример: id context.release
    dup 0= over constants.CTX_COUNT >= or
    if drop exit then

    dup clear 1 swap << invert ctx_bitmap @ and ctx_bitmap !
;

: find_free ( -- id-or-CTX_NONE )
    \ Ищет свободный банк без резервирования. Возвращает CTX_NONE, если все заняты.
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
    \ Читает ячейку стека данных по индексу 0..255 без изменения DSP. За пределами текущей глубины возвращает 0.
    \ Пример: id 5 context.dstack_read . cr
    constants.CTX_DSTACK + read
;

: dstack_write ( value id index -- )
    \ Записывает ячейку стека данных без изменения DSP.
    \ Пример: value id 5 context.dstack_write
    constants.CTX_DSTACK + write
;

: rstack_read ( id index -- value )
    \ Читает ячейку стека возвратов по индексу 0..255 без изменения RSP. За пределами текущей глубины возвращает 0.
    \ Пример: id 10 context.rstack_read . cr
    constants.CTX_RSTACK + read
;

: rstack_write ( value id index -- )
    \ Записывает ячейку стека возвратов без изменения RSP.
    \ Пример: value id 10 context.rstack_write
    constants.CTX_RSTACK + write
;

: save_regs ( id buffer -- )
    \ Копирует 13 регистров банка в начало буфера по словному адресу buffer.
    \ Пример: id buf context.save_regs
    0
    begin
        dup 13 <
    while
        >r

        over r@ read
        over r@ + !

        r> 1 +
    repeat
    drop drop drop
;

: restore_regs ( buffer id -- )
    \ Загружает 13 регистров банка из начала буфера.
    \ Пример: buf id context.restore_regs
    0
    begin
        dup 13 <
    while
        >r

        over r@ + @
        over r@ write

        r> 1 +
    repeat
    drop drop drop
;

: save_stacks ( id buffer -- )
    \ Копирует оба стека в буфер со смещения 16 слов.
    \ Пример: id buf context.save_stacks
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
    \ Восстанавливает оба стека из буфера, сохраняя значения DSP и RSP.
    \ Пример: buf id context.restore_stacks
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
    \ Сохраняет регистры и стеки в буфер на 528 слов. Банк остаётся занят. При ошибке возвращает 0.
    \ Пример: id buf context.save . cr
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
    \ Восстанавливает стеки и регистры из буфера на 528 слов. При ошибке возвращает 0.
    \ Пример: buf id context.restore . cr
    dup 0 <=
    if drop drop 0 exit then

    dup constants.CTX_COUNT >=
    if drop drop 0 exit then

    over 0=
    if drop drop 0 exit then

    dup clear
    2dup restore_regs
    restore_stacks

    constants.CTX_ERROR @ 0=
;

\ Управление резидентностью контекста

variable victim_id \ Номер кандидата на выгрузку или CTX_NONE.
variable victim_time \ Наименьшая метка последнего запуска среди кандидатов на выгрузку.

: find_victim ( -- id-or-CTX_NONE )
    \ Ищет пользовательский банк с буфером и наименьшей меткой, пропуская текущий. При отказе возвращает CTX_NONE.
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
                dup Context.buffer @ 0 <> if
                    dup Context.last_used @ victim_time @ < if
                        dup Context.last_used @ victim_time !
                        over victim_id !
                    then
                then
                drop
            else
                drop
            then
        then

        1 +
    repeat

    drop victim_id @
;

: unload ( ctx -- success )
    \ Сохраняет контекст и освобождает его банк. Для уже выгруженного возвращает 1, для текущего 0.
    \ Пример: ctx_a context.unload . cr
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
    \ Проверяет привязку или загружает контекст из буфера, при необходимости вытесняя другой. При отказе возвращает 0.
    \ Пример: ctx_a context.load . cr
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

: ensure_resident ( ctx -- id-or-CTX_NONE )
    \ Возвращает номер банка, загружая контекст из памяти при необходимости. При ошибке возвращает CTX_NONE.
    \ Пример: ctx_a context.ensure_resident . cr

    dup 0= if drop CTX_NONE exit then

    dup load 0= if
        drop CTX_NONE exit
    then

    assign Context c
    c.id @
;

: switch_to ( ctx -- success )
    \ Загружает контекст, обновляет метку использования и записывает номер банка в MCTX. При отказе возвращает 0.
    \ Пример: ctx_b context.switch_to . cr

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

: current_ctx ( -- ctx-or-0 )
    \ Возвращает указатель из таблицы выбранного банка или 0 для пустой записи.
    \ Пример: context.current_ctx . cr

    current ctx_table + @
;

: is_resident ( ctx -- flag )
    \ Проверяет номер банка и обратную ссылку на контекст в таблице. Для нулевого указателя возвращает 0.
    \ Пример: ctx_a context.is_resident . cr

    dup 0= if exit then

    assign Context c

    c.id @ CTX_NONE = if 0 exit then
    c.id @ 0 <= if 0 exit then
    c.id @ constants.CTX_COUNT >= if 0 exit then

    c.id @ ctx_table + @ c =
;
