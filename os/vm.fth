#include "constants.fth"

variable used_pages 1026 allot \ Карта физических страниц. Первые 64 бита резервируют встроенную память.
variable using_pt \ Ячейка для признака использования таблицы страниц. В этом модуле к ней нет обращений.

: clear_page ( addr -- )
    \ Обнуляет страницу из 64 слов по любому адресу слова внутри неё.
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

variable available \ Число свободных кадров внешней памяти.

: count_free_pages ( -- count )
    \ Возвращает число свободных физических страниц по счётчику распределителя.
    \ Пример: vm.count_free_pages . cr
    available @
;

: frame_ok ( pa -- flag )
    \ Проверяет границы внешней памяти и выравнивание физического адреса на границу страницы.
    \ Пример: pa vm.frame_ok . cr
    dup constants.SDRAM_BASE >=
    over constants.SDRAM_END <= and
    swap 63 and 0= and
;

: bitmap_bit ( pa -- bitmap_addr mask )
    \ Вычисляет словный адрес ячейки карты занятости и маску кадра по его физическому адресу.
    \ Пример: pa vm.bitmap_bit . . cr
    dup 11 >> used_pages + swap
    6 >> 31 and
    0x80000000 swap >>
;

: allocated ( pa -- flag )
    \ Проверяет бит занятости кадра. Возвращает 0 для неверного адреса или свободной страницы.
    \ Пример: pa vm.allocated . cr
    dup frame_ok 0= if drop 0 exit then
    bitmap_bit swap @ and 0 <>
;

: free_page ( pa -- )
    \ Снимает бит занятого кадра и увеличивает счётчик свободных страниц. Повторный вызов пропускает.
    \ Пример: pa vm.free_page
    dup allocated 0= if drop exit then

    bitmap_bit invert over @ and swap !

    available @ 1 + available !
;

: allocate_page ( -- pa-or-0 )
    \ Занимает первую свободную страницу без очистки. Возвращает физический словный адрес или 0.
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
    \ Копирует 64 слова из исходной страницы в целевую. Оба адреса округляет вниз до начала страницы.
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
    \ Записывает в PTBR физический адрес корня в словах и флаги режима. Сбрасывает TLB.
    \ Пример: vm.root.addr @ constants.PTBR_MULTI or vm.set_ptbr
    ptbr csr!
;

struct PgTBL
    \ Описывает страницу таблицы и её положение в дереве трансляции.
    cell addr \ Физический адрес таблицы в словах
    cell level \ Номер уровня, заданный владельцем дескриптора
endstruct

: create_page_table ( ptr -- ptr-or-0 )
    \ Выделяет пустую таблицу уровня 0. Возвращает указатель на тот же дескриптор или 0 при нехватке памяти.
    \ Пример: tbl vm.create_page_table . cr
    assign PgTBL pgtbl

    allocate_page dup 0= if exit then
    pgtbl.addr !
    pgtbl.addr @ clear_page
    0 pgtbl.level !

    pgtbl
;

: get_pte ( ptr index -- pte )
    \ Читает запись таблицы по индексу от 0 до 63. При выходе за границы возвращает 0.
    \ Пример: tbl 3 vm.get_pte . cr
    dup 6 >> if
        drop drop 0 exit
    then

    swap assign PgTBL pgtbl
    pgtbl.addr @ + @
;

: set_pte ( pte ptr index -- )
    \ Записывает PTE по индексу от 0 до 63. Пропускает индекс за границами таблицы.
    \ Пример: pte tbl 3 vm.set_pte
    dup 6 >> if
        drop drop drop exit
    then

    swap assign PgTBL pgtbl
    pgtbl.addr @ + !
;

: get_level ( ptr -- level )
    \ Возвращает уровень из дескриптора таблицы страниц.
    \ Пример: tbl vm.get_level . cr
    assign PgTBL pgtbl
    pgtbl.level @
;

: set_level ( level ptr -- )
    \ Меняет поле уровня дескриптора без перестройки дерева таблиц.
    \ Пример: 1 tbl vm.set_level
    assign PgTBL pgtbl
    pgtbl.level !
;

struct Block
    \ Описывает участок кучи с заголовком перед данными.
    cell block_size \ Размер данных в байтах без заголовка
    cell flags \ Признак свободного или занятого блока
    cell next \ Байтовый адрес следующего заголовка или 0
endstruct

#define BLOCK_FREE 0 \ Свободный блок кучи.
#define BLOCK_USED 1 \ Блок, занятый вызывающим кодом.

: align_size ( size -- aligned )
    \ Округляет размер вверх до ближайшего числа байтов, кратного четырём.
    \ Пример: 13 vm.align_size . cr
    3 + 0xFFFFFFFC and
;

struct Heap
    \ Хранит список блоков и баланс памяти кучи.
    cell heap_size \ Общий объём выделенных страниц в байтах
    cell free_size \ Доступные байты данных без заголовков
    cell heap_head \ Байтовый адрес первого заголовка или 0
endstruct

Heap heap \ Список блоков кучи и счётчики байтов.

: capacity ( -- bytes )
    \ Возвращает число байтов страницы, доступных для данных после заголовка блока.
    \ Пример: vm.capacity . cr
    constants.PAGE_BYTES Block.size -
;

: heap_reserve ( -- block-or-0 )
    \ Добавляет свободный блок в начало кучи. Возвращает байтовый адрес заголовка или 0 при нехватке страниц.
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
    \ Сбрасывает список и счётчики кучи. Если первую страницу получить не удалось, останавливает процессор.
    \ Пример: vm.heap_init
    0 heap.heap_size !
    0 heap.free_size !
    0 heap.heap_head !

    heap_reserve 0= if halt then
;

: init_tail ( next size_bytes ptr -- ptr )
    \ Готовит заголовок свободного остатка размером size_bytes и возвращает его исходный адрес.
    \ Пример: next_block size_bytes tail_ptr vm.init_tail drop
    assign Block tail

    tail.block_size !
    tail.next !
    BLOCK_FREE tail.flags !

    tail
;

: split_tail ( size_bytes ptr -- )
    \ Отделяет свободный остаток после size_bytes байтов данных и вставляет его в список после блока.
    \ Пример: size_bytes block_ptr vm.split_tail
    assign Block b

    dup b + Block.size +

    swap b.block_size @ swap -
    Block.size -

    b.next @ swap rot
    init_tail b.next !
;

: take_block ( size_bytes ptr -- data_ptr )
    \ Занимает блок под size_bytes байтов, отделяет пригодный остаток и возвращает байтовый адрес данных.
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
    \ Выделяет блок с выравниванием 4 байта. При недопустимом размере или нехватке памяти возвращает 0.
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

: merge_pair ( ptr -- merged )
    \ Объединяет два смежных свободных блока одной страницы. Возвращает 1 при слиянии и 0 при отказе.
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
    \ Объединяет соседние свободные блоки в пределах каждой страницы и учитывает байты их заголовков.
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
    \ Освобождает данные по байтовому указателю и объединяет свободные блоки. Пропускает нулевой и уже свободный блок.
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
    \ Проверяет, что физический адрес таблицы ненулевой, кратен 64 словам и попадает в память.
    \ Пример: table_pa vm.table_ok . cr
    dup 0 >
    over constants.SDRAM_END <= and

    swap constants.PAGE_OFFSET_MASK
    and 0= and
;

: walk ( root_ptr va -- pte_addr-or-0 )
    \ Ищет конечную запись для виртуального адреса в четырёх уровнях. Возвращает её словный адрес или 0.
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
    \ Спускается по индексам va и выделяет недостающие таблицы. Возвращает адрес ячейки или 0 с откатом новых таблиц.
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
    \ Находит пустую или конечную ячейку, создавая промежуточные таблицы. При ошибке возвращает 0.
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
    \ Перезаписывает PTBR текущим значением и сбрасывает кэш трансляций.
    \ Пример: vm.flush_tlb
    ptbr csr@ ptbr csr!
;

: map_page ( root va pa flags -- success )
    \ Заполняет свободную запись и сбрасывает TLB. Возвращает 1 при успехе и 0 при отказе.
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
    \ Удаляет отображение выровненной страницы и сбрасывает TLB. Оставляет кадр занятым. При отказе возвращает 0.
    \ Пример: vm.root va vm.unmap_page . cr
    dup 63 and if drop drop 0 exit then
    walk dup 0= if exit then
    0 swap !
    flush_tlb 1
;

: translate_address ( root va -- pa-or-0 success )
    \ Переводит виртуальный адрес слова в физический с учётом смещения. При ошибке возвращает два нуля.
    \ Пример: vm.root va vm.translate_address . . cr
    dup 63 and >r
    walk dup 0= if r> drop 0 exit then
    @ constants.PTE_PPN_MASK and
    dup table_ok 0= if drop r> drop 0 0 exit then
    r> + 1
;

: protect_page ( root va flags -- ok )
    \ Меняет права отображённой страницы занятого кадра и сбрасывает TLB. Возвращает 1 при успехе и 0 при отказе.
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

#define DEMAND_START 0x00100000 \ Первый виртуальный адрес слова в области выделения по требованию.
#define DEMAND_END   0x00110000 \ Исключающая верхняя граница области выделения в словных адресах.

PgTBL fault_root \ Дескриптор активного корня при обработке ошибки страницы.

: fault_stop ( -- )
    \ Печатает причину сбоя, виртуальный адрес и счётчик команд, затем останавливает процессор.
    \ Пример: vm.fault_stop
    ." VM fault cause=" mcause csr@ .
    ."  va=" mtval csr@ .
    ."  pc=" mepc csr@ . cr halt
;

: handle_page_fault ( -- )
    \ Выделяет обнулённую страницу при первом чтении или записи в разрешённом диапазоне. При отказе останавливает процессор.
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

variable releasing \ Режим обхода таблиц. Ноль включает проверку, единица включает освобождение.

: visit_tables ( pa level -- ok )
    \ Проверяет дерево таблиц до заданной глубины и при включённом освобождении возвращает страницы таблиц в пул.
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
    \ Освобождает таблицы и обнуляет адрес корня. Кадры данных сохраняет. Для активного корня возвращает 0.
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

variable cp_root \ Дескриптор корня для копирования пользовательских данных.
variable cp_right \ Маска прав и направление копирования между ядром и процессом.
variable cp_write \ Флаг второго прохода, при котором переносятся данные.
variable cp_va \ Текущий виртуальный адрес слова пользователя.
variable cp_ka \ Текущий словный адрес буфера ядра.
variable cp_left \ Число слов до конца копирования.

: cp_span ( -- count )
    \ Возвращает длину следующего фрагмента в словах до конца страницы или диапазона.
    \ Пример: vm.cp_span . cr
    64 cp_va @ 63 and -

    dup cp_left @ > if
        drop cp_left @
    then
;

: cp_page ( -- pa-or-0 )
    \ Возвращает физический адрес слова после проверки прав и занятости кадра или 0 при отказе.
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
    \ Копирует слова в пределах кадра и сдвигает адрес буфера ядра. Направление задаёт маска прав.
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
    \ Проверяет страницы или копирует слова в зависимости от режима прохода. При отказе возвращает 0.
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
    \ Проверяет диапазон до копирования. Маска 0x28 задаёт запись, а 0x24 задаёт чтение. При отказе возвращает 0.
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
    \ Проверяет право записи и переносит слова из буфера ядра в память пользователя. При отказе возвращает 0.
    \ Пример: vm.root va buf 1 vm.copy_to_user . cr
    0x28 copy_user
;

: copy_from_user ( root va ka count -- ok )
    \ Проверяет право чтения и копирует слова из памяти пользователя в буфер ядра. При отказе возвращает 0.
    \ Пример: vm.root va buf 1 vm.copy_from_user . cr
    0x24 copy_user
;

variable rg_root \ Корень таблицы для текущей операции с регионом.
variable rg_va \ Начальный виртуальный адрес региона в словах.
variable rg_pa \ Физическая база первого кадра региона в словах.
variable rg_flags \ Флаги для отображения всех страниц региона.
variable rg_n \ Длина региона в страницах.
variable rg_i \ Индекс текущей страницы или длина участка для отката.

: region_ok ( -- flag )
    \ Проверяет число страниц, выравнивание и границы виртуального диапазона в словах.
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
    \ Возвращает корень и виртуальный адрес страницы с текущим индексом региона.
    \ Пример: vm.region_at . . cr
    rg_root @
    rg_va @ rg_i @ 6 << +
;

: empty_table ( pa -- flag )
    \ Проверяет, равны ли нулю все 64 записи таблицы по физическому адресу.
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
    \ Освобождает пустые дочерние таблицы на пути к виртуальному адресу и обнуляет ссылки на них.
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
    \ Снимает отображения обработанной части региона в обратном порядке и освобождает пустые таблицы.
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
    \ Отображает последовательность занятых кадров. При ошибке отменяет созданные отображения и возвращает 0.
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
    \ Проверяет весь диапазон и снимает отображения, сохраняя кадры данных. При отказе возвращает 0.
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

PgTBL root \ Первый корень четырёхуровневой таблицы страниц.
PgTBL other \ Второй независимый корень таблицы страниц.

: init ( -- )
    \ Резервирует память ядра, создаёт два корня таблиц, печатает их адреса и готовит кучу.
    \ Пример: vm.init
    0xFFFFFFFF used_pages !
    0xFFFFFFFF used_pages 1 + !

    2
    begin
        dup 1026 <
    while
        0 over used_pages + !
        1 +
    repeat
    drop

    constants.SDRAM_PAGES available !

    root create_page_table drop
    other create_page_table drop

    ." root: " root.addr @ . cr
    ." other: " other.addr @ . cr

    heap_init
;
