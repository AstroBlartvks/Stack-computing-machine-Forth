\ Управляет физическими страницами, кучей ядра и виртуальной памятью процессов.
\ Страница занимает 64 слова по 4 байта. Адреса va, pa и ka измеряются в словах.
\ Указатели на структуры и блоки кучи измеряются в байтах. Корень дерева задаётся
\ указателем на дескриптор PgTBL, а его поле addr хранит физический адрес в словах.
\ Для работы с памятью сначала вызовите vm.init. Снятие отображения сохраняет
\ кадр данных. Освобождайте его после удаления всех ссылок на страницу.

#include "constants.fth"

variable used_pages 1026 allot \ Карта занятости кадров. Единица отмечает занятый кадр. Первые 64 бита резервируют встроенную память.
variable frame_start \ Первый кадр за образом ядра.
variable using_pt \ Ячейка для признака использования таблиц страниц. Код vm к ней не обращается.

: clear_page ( addr -- )
    \ Обнуляет все 64 слова страницы, содержащей адрес addr. Принимает адрес любого слова этой страницы.
    \ Пример: pa vm.clear_page
    6 >>

    dup 1 + 6 << swap 6 <<

    begin
        2dup >
    while
        dup 0x00000000 swap !
        1 +
    repeat
    drop drop
;

variable available \ Счётчик свободных кадров SDRAM. Выделение уменьшает его на единицу, освобождение увеличивает.

: count_free_pages ( -- count )
    \ Возвращает число свободных кадров SDRAM. Каждый кадр вмещает 64 слова, или 256 байт.
    \ Пример: vm.count_free_pages . cr
    available @
;

: frame_ok ( pa -- flag )
    \ Проверяет, что pa указывает на первое слово страницы SDRAM. Для адреса внутри страницы возвращает 0.
    \ Пример: pa vm.frame_ok . cr
    dup frame_start @ >=
    over constants.SDRAM_END <= and
    swap 63 and 0= and
;

: bitmap_bit ( pa -- bitmap_addr mask )
    \ Находит слово карты занятости и маску кадра по адресу pa. Первому кадру в группе из 32 соответствует старший бит.
    \ Пример: pa vm.bitmap_bit . . cr
    dup 11 >> used_pages + swap
    6 >> 31 and
    0x80000000 swap >>
;

: allocated ( pa -- flag )
    \ Проверяет, выделен ли кадр по адресу pa. Для свободного кадра и адреса вне границ или без выравнивания возвращает 0.
    \ Пример: pa vm.allocated . cr
    dup frame_ok 0= if drop 0 exit then
    bitmap_bit swap @ and 0 <>
;

: free_page ( pa -- )
    \ Возвращает занятый кадр в пул без очистки данных. Для свободного кадра или неверного адреса оставляет счётчик прежним.
    \ Пример: pa vm.free_page
    dup allocated 0= if drop exit then

    bitmap_bit invert over @ and swap !

    available @ 1 + available !
;

: allocate_page ( -- pa-or-0 )
    \ Выделяет кадр без очистки. Возвращает физический адрес первого слова или 0, если свободных кадров нет.
    \ Пример: vm.allocate_page . cr
    0
    begin
        dup used_pages + @ 0xFFFFFFFF =
    while
        1 +
        dup 1026 = if drop 0 exit then
    repeat

    dup used_pages +
    0 >r
    begin
        dup @ r@ << 31 >> 0 <>
    while
        r> 1 + >r
    repeat

    dup @ 0x80000000 r@ >> or over !

    drop

    available @ 1 - available !

    5 << r> + 6 <<
;

: copy_page ( src_addr dst_addr -- )
    \ Копирует целую страницу из src_addr в dst_addr. Смещения внутри обеих страниц игнорирует.
    \ Пример: src_pa dst_pa vm.copy_page
    6 >> 6 << swap 6 >> 6 <<

    >r 64 \\ addr_to 64
    begin
        dup 0 >
    while
        1 -
        2dup +
        over r@ + @ swap !
    repeat

    drop drop
    r> drop
;

: set_ptbr ( ptbr -- )
    \ Записывает в PTBR физический адрес корня в словах вместе с битами режима MMU и сбрасывает TLB.
    \ Пример: vm.root.addr @ constants.PTBR_MULTI or vm.set_ptbr
    ptbr csr!
;

struct PgTBL
    \ Связывает дескриптор с физической страницей из 64 записей. Поле addr хранит адрес в словах, поле level хранит номер уровня.
    cell addr \ Физический адрес таблицы в словах
    cell level \ Номер уровня, заданный владельцем дескриптора
endstruct

: create_page_table ( ptr -- ptr-or-0 )
    \ Выделяет пустую таблицу уровня 0. Возвращает тот же указатель на дескриптор или 0 при нехватке кадров.
    \ Пример: tbl vm.create_page_table . cr
    assign PgTBL pgtbl

    allocate_page dup 0= if exit then
    pgtbl.addr !
    pgtbl.addr @ clear_page
    0 pgtbl.level !

    pgtbl
;

: get_pte ( ptr index -- pte )
    \ Читает запись по индексу от 0 до 63. Для пустой записи или неверного индекса возвращает 0.
    \ Пример: tbl 3 vm.get_pte . cr
    dup 6 >> if
        drop drop 0 exit
    then

    swap assign PgTBL pgtbl
    pgtbl.addr @ + @
;

: set_pte ( pte ptr index -- )
    \ Записывает PTE по индексу от 0 до 63. Неверный индекс пропускает. Для активной таблицы требуется сброс TLB.
    \ Пример: pte tbl 3 vm.set_pte
    dup 6 >> if
        drop drop drop exit
    then

    swap assign PgTBL pgtbl
    pgtbl.addr @ + !
;

: get_level ( ptr -- level )
    \ Читает номер уровня из дескриптора. При создании таблицы это поле равно 0.
    \ Пример: tbl vm.get_level . cr
    assign PgTBL pgtbl
    pgtbl.level @
;

: set_level ( level ptr -- )
    \ Записывает уровень в дескриптор. Структура дерева и содержимое записей при этом сохраняются.
    \ Пример: 1 tbl vm.set_level
    assign PgTBL pgtbl
    pgtbl.level !
;

struct Block
    \ Описывает блок кучи. Заголовок занимает три слова перед данными, размеры и адрес следующего блока указаны в байтах.
    cell block_size \ Размер данных в байтах без заголовка
    cell flags \ Признак свободного или занятого блока
    cell next \ Байтовый адрес следующего заголовка или 0
endstruct

#define BLOCK_FREE 0 \ Помечает блок, который распределитель может выдать повторно.
#define BLOCK_USED 1 \ Помечает выделенный блок до его освобождения через vm.free.

: align_size ( size -- aligned )
    \ Округляет размер в байтах вверх до границы слова. Размер, кратный четырём, сохраняет.
    \ Пример: 13 vm.align_size . cr
    3 + 0xFFFFFFFC and
;

struct Heap
    \ Хранит байтовый адрес первого блока, общий размер страниц кучи и число свободных байтов без заголовков.
    cell heap_size \ Общий объём выделенных страниц в байтах
    cell free_size \ Доступные байты данных без заголовков
    cell heap_head \ Байтовый адрес первого заголовка или 0
endstruct

Heap heap \ Список блоков и счётчики памяти ядра в байтах. Состояние разделяют все вызовы выделения и освобождения.

: capacity ( -- bytes )
    \ Возвращает максимальный размер одного запроса к vm.malloc в байтах с учётом заголовка блока.
    \ Пример: vm.capacity . cr
    constants.PAGE_BYTES Block.size -
;

: heap_reserve ( -- block-or-0 )
    \ Добавляет в кучу страницу с одним свободным блоком. Возвращает байтовый адрес заголовка или 0 при нехватке памяти.
    \ Пример: vm.heap_reserve . cr
    allocate_page dup 0= if exit then

    2 <<
    assign Block b

    capacity b.block_size !
    BLOCK_FREE b.flags !

    heap.heap_head @ b.next !
    b heap.heap_head !

    heap.heap_size @ constants.PAGE_BYTES +
    heap.heap_size !

    heap.free_size @ capacity +
    heap.free_size !

    b
;

: heap_init ( -- )
    \ Сбрасывает счётчики и список блоков кучи. Если первый кадр недоступен, останавливает процессор.
    \ Пример: vm.heap_init
    0 heap.heap_size !
    0 heap.free_size !
    0 heap.heap_head !

    heap_reserve 0= if halt then
;

: init_tail ( next size_bytes ptr -- ptr )
    \ Создаёт по адресу ptr свободный блок с указанным размером данных и ссылкой next. Возвращает ptr.
    \ Пример: next_block size_bytes tail_ptr vm.init_tail drop
    assign Block tail

    tail.block_size !
    tail.next !
    BLOCK_FREE tail.flags !

    tail
;

: split_tail ( size_bytes ptr -- )
    \ Отделяет остаток после size_bytes байтов данных и вставляет его в список. Для остатка нужен заголовок и хотя бы 4 байта.
    \ Пример: size_bytes block_ptr vm.split_tail
    assign Block b

    dup b + Block.size +

    swap b.block_size @ swap -
    Block.size -

    b.next @ swap rot
    init_tail b.next !
;

: take_block ( size_bytes ptr -- data_ptr )
    \ Помечает свободный блок занятым и возвращает байтовый адрес данных. Если остатка мало для нового блока, занимает блок целиком.
    \ Пример: size_bytes block_ptr vm.take_block . cr
    assign Block b

    b.block_size @ over -
    Block.size 4 + >= if

        dup b split_tail
        b.block_size !

        heap.free_size @ Block.size -
        heap.free_size !
    else
        drop
    then

    BLOCK_USED b.flags !

    heap.free_size @ b.block_size @ -
    heap.free_size !

    b Block.size +
;

: malloc ( size_bytes -- ptr-or-0 )
    \ Выделяет до одной страницы с учётом заголовка. Возвращает байтовый указатель или 0 при ошибке размера либо нехватке памяти.
    \ Пример: 64 vm.malloc . cr
    dup 0 <= over capacity > or
    if
        drop 0 exit
    then

    align_size

    heap.heap_head @

    begin dup while

        dup Block.flags @ BLOCK_FREE = if

            2dup Block.block_size @ <= if
                take_block exit
            then

        then

        Block.next @
    repeat

    drop

    heap_reserve dup 0= if
        drop drop 0 exit
    then

    take_block
;

#define MLC_ERR_HLT      0x00
#define MLC_ERR_CONTINUE 0x01

: if_malloc_bad ( cause -- )
    \ Обработчик, если malloc не выделил память
    \ Пример: MLC_ERR_CONTINUE if_malloc_bad
    0 swap
    dup MLC_ERR_HLT = if
        halt
    then

    dup MLC_ERR_CONTINUE = if
        swap drop 1 swap
    then

    swap 0 = if
        halt
    then
    drop
;

: merge_pair ( ptr -- merged )
    \ Сливает блок с его соседом по списку, если оба свободны и смежны в одной странице. Возвращает 1 при слиянии, иначе 0.
    \ Пример: block_ptr vm.merge_pair . cr
    assign Block b

    b.flags @ BLOCK_FREE <> if 0 exit then

    b.next @ dup 0= if exit then

    dup b Block.size + b.block_size @ + <>
    if drop 0 exit then

    dup 8 >> b 8 >> <>
    if drop 0 exit then

    dup Block.flags @ BLOCK_FREE <>
    if drop 0 exit then

    dup Block.block_size @
    Block.size +
    b.block_size @ +
    b.block_size !

    Block.next @ b.next !

    heap.free_size @ Block.size +
    heap.free_size !

    1
;

: merge_blocks ( -- )
    \ Объединяет смежные свободные блоки одной страницы, пока возможно слияние. Возвращает байты лишних заголовков в запас кучи.
    \ Пример: vm.merge_blocks
    heap.heap_head @

    begin dup while
        dup merge_pair 0= if
            Block.next @
        then
    repeat

    drop
;

: free ( ptr -- )
    \ Освобождает блок по байтовому указателю и объединяет соседние блоки. Пропускает 0 и уже свободный блок.
    \ Пример: data_ptr vm.free
    dup 0= if drop exit then

    Block.size -
    assign Block b

    b.flags @ BLOCK_FREE = if exit then

    BLOCK_FREE b.flags !

    heap.free_size @ b.block_size @ +
    heap.free_size !

    merge_blocks
;

: table_ok ( pa -- flag )
    \ Проверяет адрес начала таблицы в физических словах. Требует положительный адрес в пределах памяти, кратный 64.
    \ Пример: table_pa vm.table_ok . cr
    dup 0 >
    over constants.SDRAM_END <= and

    swap constants.PAGE_OFFSET_MASK
    and 0= and
;

: walk ( root_ptr va -- pte_addr-or-0 )
    \ Проходит четыре уровня по виртуальному адресу va. Возвращает адрес записи в словах или 0 при ошибке.
    \ Пример: vm.root va vm.walk . cr
    dup 30 >> if drop drop 0 exit then

    swap dup 0= if drop drop 0 exit then
    PgTBL.addr @

    24 >r

    begin r@ 6 > while

        dup table_ok 0= if
            r> drop drop drop 0 exit
        then

        over r@ >> 63 and + @

        dup 3 and constants.PTE_TABLE <> if
            r> drop drop drop 0 exit
        then

        constants.PTE_PPN_MASK and

        r> 6 - >r
    repeat

    r> drop

    dup table_ok 0= if
        drop drop 0 exit
    then

    swap 6 >> 63 and +

    dup @ 3 and 3 <> if
        drop 0
    then
;

: ensure_slot ( va table shift -- slot-or-0 )
    \ Создаёт недостающие таблицы по пути к записи. Возвращает адрес ячейки или 0, освобождая новые таблицы при отказе.
    \ Пример: va table_pa 24 vm.ensure_slot . cr
    >r
    over r@ >> 63 and +
    r> dup 6 = if drop swap drop exit then
    6 - swap

    dup @ 0= if
        >r
        allocate_page dup 0= if
            drop drop drop r> drop 0 exit
        then
        dup clear_page
        dup >r swap ensure_slot
        dup 0= if
            r> free_page r> drop
        else
            r> constants.PTE_TABLE or r> !
        then
        exit
    then

    @ dup 3 and constants.PTE_TABLE <> if drop drop drop 0 exit then
    constants.PTE_PPN_MASK and
    dup table_ok 0= if drop drop drop 0 exit then
    swap ensure_slot
;

: walk_create ( root va -- pte_addr-or-0 )
    \ Возвращает адрес пустой ячейки или существующей конечной записи. При необходимости создаёт таблицы. При ошибке возвращает 0.
    \ Пример: vm.root va vm.walk_create . cr
    dup 30 >> if drop drop 0 exit then

    swap

    dup 0= if drop drop 0 exit then

    PgTBL.addr @

    dup table_ok 0= if drop drop 0 exit then

    24 ensure_slot
    dup 0= if exit then
    dup @ dup 0= if drop exit then

    3 and 3 <> if drop 0 then
;

: flush_tlb ( -- )
    \ Сбрасывает TLB записью текущего PTBR. Сохраняет выбранный корень таблицы и режим трансляции.
    \ Пример: vm.flush_tlb
    ptbr csr@ ptbr csr!
;

: map_page ( root va pa flags -- success )
    \ Отображает кадр pa по адресу va и сбрасывает TLB. Оба адреса кратны 64 словам. При занятой записи или ошибке возвращает 0.
    \ Пример: vm.root va pa constants.PTE_USER_RW vm.map_page . cr
    dup 6 >> over 28 and 0= or if drop drop drop drop 0 exit then

    over table_ok 0= if drop drop drop drop 0 exit then

    3 or
    or >r dup 63 and if drop drop r> drop 0 exit then

    walk_create
    dup 0=
    if
        r> drop
        exit
    then
    dup @
    if
        drop r> drop 0
        exit
    then

    r> swap !
    flush_tlb 1
;

: unmap_page ( root va -- success )
    \ Снимает отображение по адресу начала страницы и сбрасывает TLB. Кадр данных остаётся занят. Возвращает 0 при отказе.
    \ Пример: vm.root va vm.unmap_page . cr
    dup 63 and if drop drop 0 exit then
    walk dup 0= if exit then
    0 swap !
    flush_tlb 1
;

: translate_address ( root va -- pa-or-0 success )
    \ Переводит виртуальный адрес слова в физический с учётом смещения. Возвращает пару pa 1 или два нуля при отказе.
    \ Пример: vm.root va vm.translate_address . . cr
    dup 63 and >r
    walk dup 0= if r> drop 0 exit then
    @ constants.PTE_PPN_MASK and
    dup table_ok 0= if drop r> drop 0 0 exit then
    r> + 1
;

: protect_page ( root va flags -- ok )
    \ Меняет права страницы и сбрасывает TLB. Возвращает 1 при успехе и 0 для неверных прав, адреса или свободного кадра.
    \ Пример: vm.root va constants.PTE_USER_R vm.protect_page . cr
    dup 6 >> over 28 and 0= or if
        drop drop drop 0 exit
    then

    3 or >r

    dup 63 and if
        drop drop r> drop 0 exit
    then

    walk dup 0= if
        r> drop exit
    then

    dup @ constants.PTE_PPN_MASK and

    dup allocated 0= if
        drop drop r> drop 0 exit
    then

    r> or swap !

    flush_tlb
    1
;

#define DEMAND_START 0x00100000 \ Задаёт первый допустимый виртуальный адрес слова для выделения памяти по требованию.
#define DEMAND_END   0x00110000 \ Задаёт верхнюю границу выделения по требованию. Слово по этому адресу лежит за пределами области.

PgTBL fault_root \ Корень из PTBR для обработки текущего сбоя. Поле addr хранит физический адрес в словах.

: fault_stop ( -- )
    \ Выводит код причины из mcause, адрес сбоя из mtval и адрес команды из mepc, затем останавливает процессор.
    \ Пример: vm.fault_stop
    ." VM fault cause=" mcause csr@ .
    ."  va=" mtval csr@ .
    ."  pc=" mepc csr@ . cr halt
;

: handle_page_fault ( -- )
    \ Выделяет чистую страницу при чтении или записи пользователя в диапазоне [DEMAND_START, DEMAND_END). При отказе останавливает процессор.
    \ Пример: vm.handle_page_fault
    mstatus csr@ constants.MSTATUS_MPP and if fault_stop then
    mcause csr@ dup 13 = swap 15 = or 0= if fault_stop then
    ptbr csr@ dup 63 and constants.PTBR_MULTI <> if drop fault_stop then
    constants.PTBR_BASE_MASK and fault_root.addr !

    mtval csr@
    dup DEMAND_START < over DEMAND_END >= or if drop fault_stop then
    constants.PAGE_BASE_MASK and
    fault_root swap \ root va
    over over walk if drop drop fault_stop then

    allocate_page dup 0= if drop drop drop fault_stop then
    dup clear_page
    dup >r constants.PTE_USER_RW map_page 0= if
        r> free_page fault_stop
    then
    r> drop
;

variable releasing \ Режим обхода дерева. Значение 0 задаёт проверку, 1 разрешает освобождать страницы таблиц.

: visit_tables ( pa level -- ok )
    \ Обходит таблицы до уровня 0. В режиме освобождения возвращает кадры таблиц в пул. При неверной ссылке возвращает 0.
    \ Пример: table_pa 3 vm.visit_tables . cr
    over allocated 0= if
        drop drop 0 exit
    then

    dup if
        >r

        dup 64 + swap

        begin
            over over >
        while
            dup @ dup if

                dup 63 and 1 <> if
                    drop drop drop
                    r> drop
                    0 exit
                then

                constants.PTE_PPN_MASK and

                r@ 1 - visit_tables 0= if
                    drop drop
                    r> drop
                    0 exit
                then

            else
                drop
            then

            1 +
        repeat

        drop 64 -
        r> drop

    else
        drop
    then

    releasing @ if
        free_page
    else
        drop
    then

    1
;

: destroy_page_table ( ptr -- ok )
    \ Освобождает таблицы и обнуляет адрес корня, сохраняя кадры данных. Для активного корня или при ошибке возвращает 0.
    \ Пример: tbl vm.destroy_page_table . cr
    dup 0= if exit then

    dup PgTBL.addr @

    dup ptbr csr@
    constants.PTBR_BASE_MASK and = if
        drop drop 0 exit
    then

    0 releasing !

    dup 3 visit_tables 0= if
        drop drop 0 exit
    then

    1 releasing !

    3 visit_tables 0= if
        drop 0 exit
    then

    0 swap PgTBL.addr !

    flush_tlb
    1
;

variable cp_root \ Указатель на корень таблиц процесса, чьи страницы проверяет текущий проход копирования.
variable cp_right \ Маска прав пользователя. Значение 0x28 задаёт запись в память процесса, 0x24 задаёт чтение из неё.
variable cp_write \ Режим прохода. При 0 проверяются страницы, при 1 переносятся данные.
variable cp_va \ Виртуальный адрес следующего слова пользователя. После каждого фрагмента сдвигается на его длину.
variable cp_ka \ Адрес следующего слова буфера ядра. Меняется при переносе данных.
variable cp_left \ Остаток копируемого диапазона в словах, включая текущий фрагмент.

: cp_span ( -- count )
    \ Возвращает число слов, которые можно скопировать за один раз до ближайшей границы страницы или конца буфера.
    \ Пример: vm.cp_span . cr
    64 cp_va @ 63 and -

    dup cp_left @ > if
        drop cp_left @
    then
;

: cp_page ( -- pa-or-0 )
    \ Возвращает физический адрес текущего слова с учётом смещения или 0, если права не подходят либо кадр свободен.
    \ Пример: vm.cp_page . cr
    cp_root @ cp_va @ walk

    dup 0= if exit then

    @

    dup cp_right @ and cp_right @ <> if
        drop 0 exit
    then

    constants.PTE_PPN_MASK and

    dup allocated 0= if
        drop 0 exit
    then

    cp_va @ 63 and +
;

: cp_chunk ( pa count -- )
    \ Копирует count слов в пределах страницы и сдвигает адрес буфера ядра. Маска 0x28 задаёт запись в память пользователя.
    \ Пример: pa count vm.cp_chunk
    begin
        dup
    while
        over cp_ka @

        cp_right @ 0x28 = if
            swap
        then

        swap @ swap !

        cp_ka @ 1 + cp_ka !

        1 -
        swap 1 + swap
    repeat

    drop drop
;

: cp_pass ( va ka count -- ok )
    \ Проверяет доступ к страницам при первом проходе и копирует данные при втором. Возвращает 1 при успехе, иначе 0.
    \ Пример: va ka count vm.cp_pass . cr
    cp_left !
    cp_ka !
    cp_va !

    begin
        cp_left @
    while
        cp_page dup 0= if exit then

        cp_write @ if
            cp_span cp_chunk
        else
            drop
        then

        cp_span

        dup cp_va @ + cp_va !
        cp_left @ swap - cp_left !
    repeat

    1
;

: copy_user ( root va ka count mask -- ok )
    \ Проверяет диапазон до копирования. Маска 0x28 задаёт запись пользователю, а 0x24 задаёт чтение. При отказе возвращает 0.
    \ Пример: vm.root va buf 1 0x24 vm.copy_user . cr
    cp_right !
    cp_left !
    cp_ka !
    cp_va !
    cp_root !

    cp_left @ 0= if 1 exit then

    cp_left @ 0 <
    cp_left @ 0x201000 > or if
        0 exit
    then

    cp_va @ 0 <
    cp_va @ 0x40000000 cp_left @ - > or if
        0 exit
    then

    cp_ka @ 0 <
    cp_ka @ constants.SDRAM_END 1 +
    cp_left @ - > or if
        0 exit
    then

    cp_va @ cp_ka @ cp_left @

    0 cp_write !

    cp_va @ cp_ka @ cp_left @
    cp_pass 0= if
        drop drop drop 0 exit
    then

    1 cp_write !
    cp_pass
;

: copy_to_user ( root va ka count -- ok )
    \ Переносит count слов из ядра в память пользователя после проверки прав записи. При отказе возвращает 0.
    \ Пример: vm.root va buf 1 vm.copy_to_user . cr
    0x28 copy_user
;

: copy_from_user ( root va ka count -- ok )
    \ Переносит count слов из памяти пользователя в ядро после проверки прав чтения. При отказе возвращает 0.
    \ Пример: vm.root va buf 1 vm.copy_from_user . cr
    0x24 copy_user
;

variable rg_root \ Указатель на корень таблиц для отображения или снятия региона.
variable rg_va \ Виртуальный адрес первого слова региона. Должен быть кратен 64.
variable rg_pa \ Физический адрес первого кадра в словах. При отображении следующие кадры идут подряд.
variable rg_flags \ Общие права доступа для всех страниц создаваемого отображения.
variable rg_n \ Количество страниц региона. Каждая страница занимает 64 слова.
variable rg_i \ Индекс проверяемой страницы. При откате равен числу созданных отображений, которые осталось снять.

: region_ok ( -- flag )
    \ Проверяет длину региона в страницах и выравнивание начального адреса. Весь диапазон должен помещаться в 30 бит словного адреса.
    \ Пример: vm.region_ok . cr
    rg_n @ 0 <=
    rg_n @ constants.SDRAM_PAGES > or if
        0 exit
    then

    rg_va @ 63 and if
        0 exit
    then

    rg_va @ 0 >=
    rg_va @ 0x40000000 rg_n @ 6 << - <= and
;

: region_at ( -- root va )
    \ Возвращает дескриптор корня и виртуальный адрес текущей страницы. Каждая следующая страница смещена на 64 слова.
    \ Пример: vm.region_at . . cr
    rg_root @
    rg_va @ rg_i @ 6 << +
;

: empty_table ( pa -- flag )
    \ Проверяет все 64 записи таблицы по физическому адресу pa. Возвращает 1, только если каждая запись равна нулю.
    \ Пример: table_pa vm.empty_table . cr
    dup 64 + swap

    begin
        over over >
    while
        dup @ if
            drop drop 0 exit
        then

        1 +
    repeat

    drop drop
    1
;

: trim_path ( va table shift -- )
    \ Удаляет пустые дочерние таблицы снизу вверх после снятия отображения. Корневую таблицу сохраняет.
    \ Пример: va table_pa 24 vm.trim_path
    dup 6 = if
        drop drop drop exit
    then

    >r

    over r@ >> 63 and +

    dup @ constants.PTE_PPN_MASK and

    dup allocated 0= if
        drop drop drop r> drop exit
    then

    r> 6 - >r

    swap r> swap >r

    over >r trim_path

    r> dup empty_table if
        0 r@ !
        free_page
    else
        drop
    then

    r> drop
;

: remove_prefix ( -- )
    \ Снимает отображения уже обработанных страниц в обратном порядке. Удаляет пустые таблицы и сохраняет кадры данных.
    \ Пример: vm.remove_prefix
    begin
        rg_i @
    while
        rg_i @ 1 - rg_i !

        region_at unmap_page drop

        region_at swap
        PgTBL.addr @ 24 trim_path
    repeat
;

: map_region ( root va pa pages flags -- ok )
    \ Отображает подряд pages занятых кадров с одинаковыми правами. При сбое снимает новые отображения и возвращает 0.
    \ Пример: vm.root va pa 2 constants.PTE_USER_RW vm.map_region . cr
    rg_flags !
    rg_n !
    rg_pa !
    rg_va !
    rg_root !

    region_ok 0= if 0 exit then

    rg_pa @ frame_ok 0= if
        0 exit
    then

    rg_pa @
    constants.SDRAM_END 1 + rg_n @ 6 << - > if
        0 exit
    then

    0 rg_i !

    begin
        rg_i @ rg_n @ <
    while
        rg_pa @ rg_i @ 6 << +

        dup allocated 0= if
            drop remove_prefix 0 exit
        then

        >r
        region_at r> rg_flags @ map_page 0= if
            remove_prefix 0 exit
        then

        rg_i @ 1 + rg_i !
    repeat

    1
;

: unmap_region ( root va pages -- ok )
    \ Проверяет наличие всех отображений до их удаления. При пропуске возвращает 0. При успехе сохраняет кадры данных и возвращает 1.
    \ Пример: vm.root va 2 vm.unmap_region . cr
    rg_n !
    rg_va !
    rg_root !

    region_ok 0= if 0 exit then

    0 rg_i !

    begin
        rg_i @ rg_n @ <
    while
        region_at walk 0= if
            0 exit
        then

        rg_i @ 1 + rg_i !
    repeat

    remove_prefix
    1
;

PgTBL root \ Основной дескриптор дерева страниц. При инициализации получает собственный пустой корень.
PgTBL other \ Дополнительный дескриптор с отдельным корнем для независимых отображений.

: init_image ( words -- )
    \ Резервирует память под образ с адреса 0 с шагом в 32 страницы.
    \ Пример: 12288 vm.init_image
    dup 0 < over constants.SDRAM_END 2048 - > or if drop halt then
    dup constants.SDRAM_BASE < if drop constants.SDRAM_BASE then
    2047 + 11 >> dup 11 << frame_start !
    0
    begin dup 1026 < while
        2dup > if 0xFFFFFFFF else 0 then
        over used_pages + !
        1 +
    repeat
    drop
    2 - 5 << constants.SDRAM_PAGES swap - available !
    root create_page_table 0= if halt then
    other create_page_table 0= if halt then
    ." root: " root.addr @ . cr
    ." other: " other.addr @ . cr
    heap_init
;

: init ( -- )
    \ Обычная загрузка из встроенной памяти.
    \ Пример: vm.init
    constants.BRAM_WORDS init_image
;
