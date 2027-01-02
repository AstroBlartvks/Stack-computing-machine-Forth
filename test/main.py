import cocotb
from cocotb.triggers import Timer

from compiler.translator import translate
from compiler.isa import to_bytes

NOP     = 0x00000000
HALT    = 0x01000000
LIT     = 0x10000000
ADD     = 0x20000000
SUB     = 0x21000000
LOAD    = 0x30000000
STORE   = 0x31000000
JMP     = 0x40000000
JZ      = 0x41000000
CALL    = 0x42000000
RET     = 0x43000000

DUP     = 0x11000000
DROP    = 0x12000000
SWAP    = 0x13000000
OVER    = 0x14000000

EQ      = 0x25000000
LT      = 0x26000000
GT      = 0x2A000000

AND     = 0x27000000
OR      = 0x28000000
INVERT  = 0x29000000

SHL     = 0x2B000000
SHR     = 0x2C000000
SAR     = 0x2D000000

EXECUTE = 0x44000000
TO_R    = 0x50000000
R_FROM  = 0x51000000
R_FETCH = 0x52000000

ECALL     = 0x60000000
MRET      = 0x61000000
CSR_READ  = 0x62000000
CSR_WRITE = 0x63000000

MSTATUS  = 0
MEPC     = 1
MTVEC    = 2
MSCRATCH = 3
MCAUSE   = 4

IN_PORT    = 0xFFFF0000
IN_STATUS  = 0xFFFF0001
OUT_PORT   = 0xFFFF0002
OUT_STATUS = 0xFFFF0003

MASK = 0xFFFFFFFF
TRUE = MASK
FALSE = 0


def compile_words(source):
    data = to_bytes(translate(source, include_runtime=False))

    return [
        int.from_bytes(data[i:i + 4], "big")
        for i in range(0, len(data), 4)
    ]


def check_trap(dut, cause, mepc, mpp):
    assert int(dut.u_cu.MODE.value) == 1
    assert (int(dut.u_cu.MSTATUS.value) & 1) == mpp
    assert int(dut.u_datapath.MCAUSE.value) == cause
    assert int(dut.u_datapath.MEPC.value) == mepc


def check_stack(dut, *expected):
    dp = dut.u_datapath
    ctx = dp.u_context_unit
    ds = ctx.data_stack

    bank = int(ctx.bank.value)

    assert int(ds.depth.value) == len(expected)

    if len(expected) >= 1:
        assert int(dp.TOS.value) == expected[-1]

    if len(expected) >= 2:
        assert int(dp.NOS.value) == expected[-2]

    for index, value in enumerate(expected[:-2]):
        addr = (bank << 8) | index

        assert int(ds.mem[addr].value) == value

def check_bank(dut, bank, *expected):
    ctx = dut.u_datapath.u_context_unit
    ds = ctx.data_stack

    assert int(ds.sp[bank].value) == len(expected)

    if len(expected) >= 1:
        assert int(ds.t[bank].value) == expected[-1]

    if len(expected) >= 2:
        assert int(ds.n[bank].value) == expected[-2]

    for index, value in enumerate(expected[:-2]):
        addr = (bank << 8) | index

        assert int(ds.mem[addr].value) == value

async def check_linear_program(dut, program, *expected):
    await run_program(dut, program)

    assert int(dut.u_datapath.PC.value) == len(program) - 1

    check_stack(dut, *expected)


async def check_binary(dut, opcode, a, b, expected):
    program = [
        LIT, 123,
        LIT, a,
        LIT, b,
        opcode,
        HALT,
    ]

    await check_linear_program(dut, program, 123, expected)


@cocotb.test()
async def test_compiled_program(dut):
    source = "20 22 +"

    binary = to_bytes(translate(source, include_runtime=False))

    program = [
        int.from_bytes(binary[i:i + 4], "big")
        for i in range(0, len(binary), 4)
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == 42


@cocotb.test()
async def test_mul_main(dut):
    source = "7 99 *"

    binary = to_bytes(translate(source, include_runtime=False))

    program = [
        int.from_bytes(binary[i:i + 4], "big")
        for i in range(0, len(binary), 4)
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == 7*99

@cocotb.test()
async def test_div_main(dut):
    source = "17 4 /"

    binary = to_bytes(translate(source, include_runtime=False))

    program = [
        int.from_bytes(binary[i:i + 4], "big")
        for i in range(0, len(binary), 4)
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == 17//4

@cocotb.test()
async def test_mod_main(dut):
    source = "1337 10 mod"

    binary = to_bytes(translate(source, include_runtime=False))

    program = [
        int.from_bytes(binary[i:i + 4], "big")
        for i in range(0, len(binary), 4)
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == 1337%10

@cocotb.test()
async def test_mul_div_mod_main(dut):
    source = """13 3 / 13 3 mod 6 7 * halt"""

    binary = to_bytes(translate(source, include_runtime=False))

    program = [
        int.from_bytes(binary[i:i + 4], "big")
        for i in range(0, len(binary), 4)
    ]

    await run_program(dut, program)

    check_stack(dut, 4, 1, 42)

@cocotb.test()
async def test_mul_div_mod_sequence(dut):
    source = """1337 10 mod 6 * 2 / halt"""

    binary = to_bytes(translate(source, include_runtime=False))

    program = [
        int.from_bytes(binary[i:i + 4], "big")
        for i in range(0, len(binary), 4)
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == (1337 % 10 * 6) // 2

@cocotb.test()
async def test_nop(dut):
    program = [
        LIT, 10,
        LIT, 20,
        NOP,
        NOP,
        NOP,
        HALT,
    ]

    await check_linear_program(dut, program, 10, 20)


@cocotb.test()
async def test_dup(dut):
    program = [
        LIT, 10,
        LIT, 20,
        DUP,
        HALT,
    ]

    await check_linear_program(dut, program, 10, 20, 20)


@cocotb.test()
async def test_drop(dut):
    program = [
        LIT, 10,
        LIT, 20,
        LIT, 30,
        DROP,
        HALT,
    ]

    await check_linear_program(dut, program, 10, 20)


@cocotb.test()
async def test_swap(dut):
    program = [
        LIT, 10,
        LIT, 20,
        LIT, 30,
        SWAP,
        HALT,
    ]

    await check_linear_program(dut, program, 10, 30, 20)


@cocotb.test()
async def test_over(dut):
    program = [
        LIT, 10,
        LIT, 20,
        LIT, 30,
        OVER,
        HALT,
    ]

    await check_linear_program(dut, program, 10, 20, 30, 20)


@cocotb.test()
async def test_sub(dut):
    for a, b, expected in (
        (20, 5, 15),
        (5, 20, 0xFFFFFFF1),
        (10, 10, 0),
        (0, 1, MASK),
        (MASK, 1, 0xFFFFFFFE),
    ):
        await check_binary(dut, SUB, a, b, expected)


@cocotb.test()
async def test_eq(dut):
    for a, b, expected in (
        (10, 10, TRUE),
        (10, 20, FALSE),
        (20, 10, FALSE),
        (MASK, MASK, TRUE),
        (0, 0, TRUE),
    ):
        await check_binary(dut, EQ, a, b, expected)


@cocotb.test()
async def test_lt(dut):
    for a, b, expected in (
        (10, 20, TRUE),
        (20, 10, FALSE),
        (10, 10, FALSE),
        (MASK, 0, TRUE),
        (0, MASK, FALSE),
        (0x80000000, 0x7FFFFFFF, TRUE),
    ):
        await check_binary(dut, LT, a, b, expected)


@cocotb.test()
async def test_gt(dut):
    for a, b, expected in (
        (20, 10, TRUE),
        (10, 20, FALSE),
        (10, 10, FALSE),
        (0, MASK, TRUE),
        (MASK, 0, FALSE),
        (0x7FFFFFFF, 0x80000000, TRUE),
    ):
        await check_binary(dut, GT, a, b, expected)


@cocotb.test()
async def test_and(dut):
    for a, b, expected in (
        (0xAAAAAAAA, 0x55555555, 0),
        (MASK, MASK, MASK),
        (MASK, 0, 0),
        (0xAAAA5555, 0xF0F00F0F, 0xA0A00505),
    ):
        await check_binary(dut, AND, a, b, expected)


@cocotb.test()
async def test_or(dut):
    for a, b, expected in (
        (0xAAAAAAAA, 0x55555555, MASK),
        (MASK, 0, MASK),
        (0, 0, 0),
        (0xAAAA5555, 0xF0F00F0F, 0xFAFA5F5F),
    ):
        await check_binary(dut, OR, a, b, expected)


@cocotb.test()
async def test_invert(dut):
    for value, expected in (
        (0, MASK),
        (MASK, 0),
        (0xAAAAAAAA, 0x55555555),
        (0x12345678, 0xEDCBA987),
    ):
        program = [
            LIT, 123,
            LIT, value,
            INVERT,
            HALT,
        ]

        await check_linear_program(
            dut, program, 123, expected
        )


@cocotb.test()
async def test_shl(dut):
    for a, b, expected in (
        (1, 0, 1),
        (1, 1, 2),
        (1, 31, 0x80000000),
        (1, 32, 1),
        (0x80000000, 1, 0),
        (MASK, 4, 0xFFFFFFF0),
    ):
        await check_binary(dut, SHL, a, b, expected)


@cocotb.test()
async def test_shr(dut):
    for a, b, expected in (
        (0x80000000, 0, 0x80000000),
        (0x80000000, 1, 0x40000000),
        (0x80000000, 31, 1),
        (0x80000000, 32, 0x80000000),
        (MASK, 4, 0x0FFFFFFF),
    ):
        await check_binary(dut, SHR, a, b, expected)


@cocotb.test()
async def test_sar(dut):
    for a, b, expected in (
        (0x80000000, 1, 0xC0000000),
        (0x80000000, 31, MASK),
        (0x80000000, 32, 0x80000000),
        (0x40000000, 1, 0x20000000),
        (MASK, 10, MASK),
        (0xFFFFFFF8, 1, 0xFFFFFFFC),
    ):
        await check_binary(dut, SAR, a, b, expected)


@cocotb.test()
async def test_execute(dut):
    program = [
        LIT, 10,
        LIT, 9,
        EXECUTE,
        LIT, 2,
        ADD,
        HALT,
        LIT, 20,
        ADD,
        RET,
    ]

    await run_program(dut, program)

    check_stack(dut, 32)

    assert int(dut.u_datapath.PC.value) == 8
    assert int(dut.u_datapath.TORS.value) == 0
    assert int(dut.u_datapath.u_context_unit.return_stack.depth.value) == 0


@cocotb.test()
async def test_to_r(dut):
    program = [
        LIT, 10,
        LIT, 20,
        LIT, 30,
        TO_R,
        TO_R,
        HALT,
    ]

    await check_linear_program(dut, program, 10)

    assert int(dut.u_datapath.TORS.value) == 20
    assert int(dut.u_datapath.u_context_unit.return_stack.depth.value) == 2


@cocotb.test()
async def test_r_from(dut):
    program = [
        LIT, 10,
        LIT, 20,
        LIT, 30,
        TO_R,
        TO_R,
        R_FROM,
        R_FROM,
        HALT,
    ]

    await check_linear_program(dut, program, 10, 20, 30)

    assert int(dut.u_datapath.TORS.value) == 0
    assert int(dut.u_datapath.u_context_unit.return_stack.depth.value) == 0


@cocotb.test()
async def test_r_fetch(dut):
    program = [
        LIT, 10,
        LIT, 20,
        TO_R,
        R_FETCH,
        R_FETCH,
        HALT,
    ]

    await check_linear_program(dut, program, 10, 20, 20)

    assert int(dut.u_datapath.TORS.value) == 20
    assert int(dut.u_datapath.u_context_unit.return_stack.depth.value) == 1


async def tick(dut):
    dut.clk.value = 0
    await Timer(5, unit="ns")

    rx_pop = int(dut.rx_pop.value)

    dut.clk.value = 1
    await Timer(5, unit="ns")

    return rx_pop


async def reset(dut):
    dut.rst.value = 1
    dut.rx_data.value = 0
    dut.rx_valid.value = 0
    dut.tx_ready.value = 0

    await tick(dut)

    dut.rst.value = 0


async def run_program(dut, program, rx_data=None):
    await reset(dut)

    for addr, word in enumerate(program):
        dut.u_ram.memory[addr].value = word

    if rx_data is not None:
        dut.rx_data.value = rx_data
        dut.rx_valid.value = 1

    rx_count = 0

    for cycle in range(1000):
        rx_pop = await tick(dut)

        if rx_pop:
            rx_count += 1
            dut.rx_valid.value = 0

        if int(dut.Halt.value) == 1:
            dut._log.info(
                f"HALT через {cycle + 1} тактов"
            )
            return rx_count

    raise AssertionError("Процессор не остановился")


@cocotb.test()
async def test_main(dut):
    program = [
        LIT, 20,
        LIT, 22,
        ADD,
        LIT, OUT_PORT,
        STORE,
        HALT,
    ]

    await run_program(dut, program)

    assert int(dut.tx_valid.value) == 1
    assert int(dut.tx_data.value) == 42


@cocotb.test()
async def test_jmp(dut):
    program = [
        JMP | 3,    
        HALT,       
        NOP,        
        LIT,        
        42,         
        HALT,       
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == 42
    assert int(dut.u_datapath.PC.value) == 5


@cocotb.test()
async def test_jz_taken(dut):
    program = [
        LIT,        
        123,        

        LIT,        
        0,          

        JZ | 8,     

        LIT,        
        11,         
        HALT,       

        LIT,        
        22,         
        HALT,       
]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == 22
    assert int(dut.u_datapath.NOS.value) == 123
    assert int(dut.u_datapath.PC.value) == 10


@cocotb.test()
async def test_jz_not_taken(dut):
    program = [
        LIT,        
        123,        

        LIT,        
        1,          

        JZ | 8,     

        LIT,        
        11,         
        HALT,       

        LIT,        
        22,         
        HALT,       
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == 11
    assert int(dut.u_datapath.NOS.value) == 123
    assert int(dut.u_datapath.PC.value) == 7


@cocotb.test()
async def test_call_ret(dut):
    program = [
        LIT,        
        10,         
        CALL | 7,   

        LIT,        
        2,          
        ADD,        
        HALT,       

        LIT,        
        20,         
        ADD,        
        CALL | 12,  
        RET,

        LIT,        
        3,          
        ADD,        
        RET,
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.TOS.value) == 35
    assert int(dut.u_datapath.PC.value) == 6

    assert int(dut.u_datapath.TORS.value) == 0
    assert int(dut.u_datapath.u_context_unit.return_stack.depth.value) == 0


@cocotb.test()
async def test_ram_load_store(dut):
    address = 0x100
    value = 0xDEADBEEF

    program = [
        LIT, 123,     

        LIT, value,
        LIT, address,
        STORE,

        LIT, address,
        LOAD,

        HALT,
    ]

    await run_program(dut, program)

    assert int(dut.u_ram.memory[address].value) == value
    assert int(dut.u_datapath.TOS.value) == value
    assert int(dut.u_datapath.NOS.value) == 123


@cocotb.test()
async def test_mmio_rx_tx(dut):
    value = 0x12345678

    program = [
        LIT, IN_STATUS,
        LOAD,
        LIT, IN_PORT,
        LOAD,
        LIT, OUT_PORT,
        STORE,
        LIT, IN_STATUS,
        LOAD,
        HALT,
    ]

    rx_count = await run_program(
        dut, program, rx_data=value
    )

    assert rx_count == 1

    assert int(dut.tx_valid.value) == 1
    assert int(dut.tx_data.value) == value

    assert int(dut.u_datapath.NOS.value) == 1
    assert int(dut.u_datapath.TOS.value) == 0


@cocotb.test()
async def test_mmio_out_status(dut):
    program = [
        LIT, OUT_STATUS,
        LOAD,
        LIT, 42,
        LIT, OUT_PORT,
        STORE,
        LIT, OUT_STATUS,
        LOAD,
        HALT,
    ]

    await run_program(dut, program)

    assert int(dut.u_datapath.NOS.value) == 1
    assert int(dut.u_datapath.TOS.value) == 0

    assert int(dut.tx_valid.value) == 1
    assert int(dut.tx_data.value) == 42

    for _ in range(10):
        await tick(dut)

        assert int(dut.tx_valid.value) == 1
        assert int(dut.tx_data.value) == 42

    dut.tx_ready.value = 1

    await tick(dut)
    assert int(dut.tx_valid.value) == 0
    assert int(dut.Halt.value) == 1


@cocotb.test()
async def test_csr_stack(dut):
    program = compile_words("""
        10 20 30
        1337 mscratch csr!
        mscratch csr@
        halt
    """)

    await run_program(dut, program)
    check_stack(dut, 10, 20, 30, 1337)
    assert int(dut.u_datapath.MSCRATCH.value) == 1337


@cocotb.test()
async def test_ecall_machine(dut):
    program = compile_words("""
        : handler
            mcause csr@
            mepc csr@ 1 + mepc csr!
            mret
        ;
        ' handler mtvec csr!
        31 ecall +
        halt""")

    await run_program(dut, program)
    check_stack(dut, 42)
    check_trap(dut, 11, program.index(ECALL) + 1, 1)
    assert int(dut.u_datapath.PC.value) == len(program) - 1


@cocotb.test()
async def test_ecall_user_return(dut):
    program = compile_words("""
        0xFFFF0200 constant CTX_ADDR
        0xFFFF0201 constant CTX_DATA
        : handler
            1024 CTX_ADDR !
            CTX_DATA @
            0 = if
                halt
            then
            1025 CTX_ADDR !
            CTX_DATA @ 1 +
            1025 CTX_ADDR !
            CTX_DATA !
            1024 CTX_ADDR !
            mcause csr@ CTX_DATA !
            mepc csr@ 1 + mepc csr!
            mret
        ;
        : user
            41 1 ecall
            0 ecall
        ;
        ' handler mtvec csr!
        ' user mepc csr!
        mret
    """)

    await run_program(dut, program)
    check_stack(dut)
    check_bank(dut, 1, 42, 8, 0)
    second = program.index(
        ECALL,
        program.index(ECALL) + 1
    )
    check_trap(dut, 8, second, 0)


@cocotb.test()
async def test_user_illegal(dut):
    for op in ( HALT, MRET, CSR_READ | MEPC,  CSR_WRITE | MSTATUS, CSR_WRITE | MSCRATCH,):
        program = [
            LIT, 10,
            CSR_WRITE | MTVEC,
            LIT, 9,
            CSR_WRITE | MEPC,
            LIT, 42,
            MRET,
            op,
            HALT,
        ]

        await run_program(dut, program)
        check_trap(dut, 2, 9, 0)
        check_stack(dut, 42)
        assert int(dut.u_datapath.MSCRATCH.value) == 0


@cocotb.test()
async def test_machine_illegal(dut):
    for op in (0xFF000000, CSR_WRITE | MCAUSE, CSR_READ | 7, CSR_READ | 8, CSR_WRITE | 11,):
        program = [
            LIT, 7,
            CSR_WRITE | MTVEC,
            LIT, 42,
            op,
            NOP,
            HALT,
        ]

        await run_program(dut, program)
        check_trap(dut, 2, 5, 1)
        check_stack(dut, 42)
        assert int(dut.u_datapath.MSCRATCH.value) == 0


PTBR, MTVAL = 5, 6
ROOT = 8 * 64
HANDLER = 96
CODE = 4 * 64
UX = 0x33
URW = 0x2f


async def boot_mmu(dut, pc, words, handler=(HALT,), four=False):
    await reset(dut)
    ram = dut.u_ram.memory
    boot = [LIT, HANDLER, CSR_WRITE | MTVEC, LIT, pc, CSR_WRITE | MEPC,
            LIT, ROOT | (3 if four else 1), CSR_WRITE | PTBR, MRET]
    for base, block in [(0, boot), (HANDLER, handler), (CODE, words)]:
        for i, word in enumerate(block):
            ram[base + i].value = word
    for i in range(64):
        ram[ROOT+i].value = 0
    ram[ROOT].value = CODE | UX
    return ram


async def until_halt(dut):
    for _ in range(500):
        await tick(dut)
        if int(dut.Halt.value):
            return
    raise AssertionError("MMU timeout")


@cocotb.test()
async def test_mmu_lit_cross_page_and_retry(dut):
    handler = [LIT, 5*64 | UX, LIT, ROOT+1, STORE,
               CSR_READ | PTBR, CSR_WRITE | PTBR, MRET]
    ram = await boot_mmu(dut, 63, [NOP]*63 + [LIT], handler)
    ram[320].value = 1337
    ram[321].value = ECALL
    for _ in range(300):
        await tick(dut)
        if int(dut.u_datapath.PC.value) == HANDLER:
            break
    check_trap(dut, 12, 63, 0)
    assert int(dut.u_datapath.MTVAL.value) == 64
    check_stack(dut)
    for _ in range(300):
        await tick(dut)
        if int(dut.u_datapath.PC.value) == 65:
            break
    assert int(dut.u_datapath.PC.value) == 65
    assert int(dut.u_cu.MODE.value) == 0
    check_stack(dut, 1337)


@cocotb.test()
async def test_mmu_store_protection(dut):
    ram = await boot_mmu(dut, 0, [LIT, 123, LIT, 1337, LIT, 65, STORE])
    ram[ROOT+1].value = 320 | 0x27  # U, R, L, V
    ram[321].value = 999
    await until_halt(dut)
    check_trap(dut, 15, 6, 0)
    assert int(dut.u_datapath.MTVAL.value) == 65
    assert int(ram[321].value) == 999
    check_stack(dut)
    check_bank(dut, 1, 123, 1337, 65)


@cocotb.test()
async def test_mmu_load_fault_read_mtval(dut):
    await boot_mmu(dut, 0, [LIT, 128, LOAD], [CSR_READ | MTVAL, HALT])
    await until_halt(dut)
    check_trap(dut, 13, 2, 0)
    check_stack(dut, 128)
    check_bank(dut, 1, 128)


@cocotb.test()
async def test_mmu_store_load(dut):
    ram = await boot_mmu(dut, 0, [LIT, 1337, LIT, 65, STORE, LIT, 65, LOAD, ECALL])
    ram[ROOT+1].value = 320 | URW
    await until_halt(dut)
    check_trap(dut, 8, 8, 0)
    assert int(ram[321].value) == 1337
    check_stack(dut)
    check_bank(dut, 1, 1337)


@cocotb.test()
async def test_mmu_four_levels(dut):
    pc = (1<<24) | (2<<18) | (3<<12) | (4<<6)
    ram = await boot_mmu(dut, pc, [LIT, 42, ECALL], four=True)
    for frame, index in [(8, 1), (9, 2), (10, 3)]:
        ram[64*frame+index].value = ((frame+1)<<6) | 1
    ram[11*64+4].value = CODE | UX
    await until_halt(dut)
    check_trap(dut, 8, pc+2, 0)
    check_stack(dut)
    check_bank(dut, 1, 42)


@cocotb.test()
async def test_mmu_store_retry(dut):
    handler = [LIT, 320 | URW, LIT, ROOT+1, STORE,
               CSR_READ | PTBR, CSR_WRITE | PTBR, MRET]
    ram = await boot_mmu(dut, 0, [LIT, 17, LIT, 1337, LIT, 65, STORE, ECALL], handler)
    ram[321].value = 0
    writes = 0
    for _ in range(500):
        await Timer(1, unit="ns")
        if int(dut.ram_write.value) and int(dut.pa.value) == 321:
            writes += 1
        await tick(dut)
        if int(dut.u_datapath.PC.value) == 7 and not int(dut.u_cu.MODE.value):
            break
    assert int(dut.u_datapath.PC.value) == 7
    assert writes == 1 and int(ram[321].value) == 1337
    check_stack(dut, 17)


@cocotb.test()
async def test_ptbr_compiler(dut):
    program = compile_words('575 ptbr csr! ptbr csr@ mtval csr@ halt')
    await run_program(dut, program)
    check_stack(dut, 515, 0)


@cocotb.test()
async def test_high_mmio(dut):
    await run_program(dut, compile_words("""
        11 0xFE2 ! 22 0xFFF !
        3 0xFFFF0203 ! 2 0xFFFF0223 !
        99 0xFFFF0022 ! 88 0xFFFF0302 !
        0xFE2 @ 0xFFF @ 0xFFFF0203 @ 0xFFFF0223 @ halt
    """))
    check_stack(dut, 11, 22, 3, 0)
    assert not dut.tx_valid.value


@cocotb.test()
async def test_timer_map(dut):
    await run_program(dut, compile_words("""
        42 0xFFFF0103 ! 123 0xFFFF0102 !
        0xFFFF0103 @ 0xFFFF0102 @ halt
    """))
    check_stack(dut, 42, 123)


@cocotb.test()
async def test_compiled_uart(dut):
    count = await run_program(dut, compile_words("key emit halt"), rx_data=90)
    assert count == 1
    assert dut.tx_valid.value and int(dut.tx_data.value) == 90


@cocotb.test()
async def test_sdram_isolation(dut):
    await run_program(dut, compile_words("""
        11 0xFFF ! 22 0x1000 ! 33 0x200FFF !
        0xFFF @ 0x1000 @ 0x200FFF @ halt
    """))
    check_stack(dut, 11, 22, 33)


@cocotb.test()
async def test_sdram_walk_fetch_store(dut):
    # Machine code builds a page table and a user program in SDRAM.
    root, code, data = 0x1000, 0x1040, 0x200FC0
    program = []
    user = [LIT, 1337, LIT, 127, STORE, LIT, 127, LOAD, ECALL]
    for addr, word in [(root, code | UX), (root+1, data | URW), *enumerate(user, code)]:
        program.extend([LIT, word, LIT, addr, STORE])
    program.extend([LIT, HANDLER, CSR_WRITE | MTVEC, LIT, 0, CSR_WRITE | MEPC,
                    LIT, root | 1, CSR_WRITE | PTBR, MRET])
    program.extend([NOP] * (HANDLER - len(program)) + [HALT])
    await run_program(dut, program)
    check_trap(dut, 8, 8, 0)
    check_bank(dut, 1, 1337)

@cocotb.test()
async def test_mstatus_mask(dut):
    await run_program(dut, compile_words("""
        0xFFFFFFFF mstatus csr!
        mstatus csr@

        0 mstatus csr!
        mstatus csr@

        halt
    """))

    # MIE, MTIE и разрешение DMA IRQ.
    check_stack(dut, 0x1A, 0)

@cocotb.test()
async def test_timer_irq(dut):
    await run_program(dut, compile_words("""
        : handler
            mcause csr@
            halt
        ;

        : user
            begin again
        ;

        ' handler mtvec csr!
        ' user mepc csr!

        0 0xFFFF0103 !
        300 0xFFFF0102 !

        10 mstatus csr!

        mret
    """))

    check_stack(dut, 7)


# DMA и SPI через MMIO процессора
DMA = 0xffff0300
SPI = DMA+32
IO_USER, IO_VECTOR = 192, 256


def io_store(addr, value):
    return [LIT,value,LIT,addr,STORE]


def io_csr(reg, value):
    return [LIT,value,0x63000000 | reg]


async def io_boot(d, kernel, user, handler):
    for name in "rx_valid rx_data dbg_ram_en dbg_ram_we dbg_ram_addr dbg_ram_wdata".split():
        getattr(d,name).value = 0
    d.spi_miso.value = 3
    d.tx_ready.value = 1
    d.rst.value = 1
    await tick(d)
    assert len(kernel) < IO_USER
    for base, words in [(0,kernel),(IO_USER,user),(IO_VECTOR,handler)]:
        for i, word in enumerate(words):
            d.u_ram.memory[base+i].value = word
    d.rst.value = 0


async def io_run(d, stop_pc):
    # Stop before the sentinel. HALT is privileged on Forth32.
    entries = []
    for _ in range(6000):
        await tick(d)
        if int(d.dbg_pc.value) == IO_VECTOR and int(d.u_cu.mpc.value) == 0:
            entries.append((int(d.u_datapath.MCAUSE.value),int(d.u_datapath.MEPC.value)))
        assert not int(d.Halt.value)
        if int(d.dbg_pc.value) == stop_pc and int(d.u_cu.mpc.value) == 0 and not int(d.MODE.value):
            return entries
    raise AssertionError(f"timeout PC={d.dbg_pc.value} traps={entries[:8]}")


@cocotb.test()
async def test_dma_copy_irq_return(d):
    program = io_csr(2,IO_VECTOR)+io_csr(1,IO_USER)+io_csr(0,0x12)
    for i,word in enumerate([0x12345678,0x87654321,0xabcdef98,0x31415926]):
        program += io_store(0x1100+i,word)
    program += io_store(DMA,0x4400)+io_store(DMA+1,0x4800)+io_store(DMA+2,16)+io_store(DMA+3,3)
    program += [MRET]
    user = [0]*48 + [LIT,0x1203,LOAD,HALT]
    handler = [LIT,DMA+4,LOAD,LIT,400,STORE] + io_store(DMA+6,1) + [MRET]
    await io_boot(d,program,user,handler)
    entries = await io_run(d, IO_USER+len(user)-1)
    assert len(entries)==1 and entries[0][0]==9 and IO_USER <= entries[0][1] <= IO_USER+48, entries
    assert int(d.u_ram.memory[400].value)==2
    assert int(d.dma_irq.value)==0
    assert int(d.dbg_tos.value)==0x31415926
    assert [int(d.u_sdram.memory[512+i].value) for i in range(4)] == [
        0x12345678,0x87654321,0xabcdef98,0x31415926]


@cocotb.test()
async def test_masked_irq_and_user_protection(d):
    program = io_csr(2,IO_VECTOR)+io_csr(1,IO_USER)+io_csr(0,2)+io_store(DMA+3,3)+[MRET]
    user = io_store(DMA+6,1)+[LIT,DMA+4,LOAD,HALT]
    await io_boot(d,program,user,[HALT])
    assert await io_run(d, IO_USER+len(user)-1)==[]
    assert int(d.dma_irq.value)==1 and int(d.dbg_tos.value)==0


@cocotb.test()
async def test_spi_to_sdram_irq(d):
    program = io_csr(2,IO_VECTOR)+io_csr(1,IO_USER)+io_csr(0,0x12)
    program += io_store(SPI+1,0)+io_store(SPI,1)+io_store(SPI+4,4)
    program += io_store(DMA+1,0x4800)+io_store(DMA+2,4)+io_store(DMA+3,0x43)+[MRET]
    await io_boot(d,program,[0]*48+[HALT],io_store(DMA+6,1)+[MRET])
    entries = await io_run(d, IO_USER+48)
    assert len(entries)==1 and entries[0][0]==9, entries
    assert int(d.u_sdram.memory[512].value)==0xffffffff
    assert int(d.dma_irq.value)==0


@cocotb.test()
async def test_timer_first_then_pending_dma(d):
    timer = 0xffff0100
    program = io_csr(2,IO_VECTOR)+io_csr(1,IO_USER)+io_csr(0,0x1a)
    program += io_store(timer+3,0)+io_store(timer+2,0)+io_store(DMA+3,3)+[MRET]
    # The same handler postpones the timer and leaves the DMA pending.
    # After the second trap the bench stops at the handler's first instruction.
    handler = io_store(timer+3,0xffffffff)+io_store(timer+2,0xffffffff)+[MRET]
    await io_boot(d,program,[0]*16,handler)
    entries = []
    for _ in range(1000):
        await tick(d)
        if int(d.dbg_pc.value)==IO_VECTOR and int(d.u_cu.mpc.value)==0:
            entries.append((int(d.u_datapath.MCAUSE.value),int(d.u_datapath.MEPC.value)))
            if len(entries)==2:
                break
    assert entries==[(7,IO_USER),(9,IO_USER)]


async def boot_driver(dut, name):
    """Compile a word-addressed SDRAM image, then enter it from BSRAM."""
    from pathlib import Path
    from cocotb.clock import Clock
    from cocotb.triggers import FallingEdge

    src = Path(__file__).resolve().parent / "io" / name
    image = to_bytes(translate(src.read_text(encoding="utf-8"), source_path=src, origin=0x4000))
    assert len(image) <= 16384 * 4
    dut.rst.value = 1
    dut.spi_miso.value = 3
    dut.rx_valid.value = 0
    dut.rx_data.value = 0
    dut.tx_ready.value = 1
    dut.dbg_ram_en.value = 0
    dut.dbg_ram_we.value = 0
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await FallingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.u_ram.memory[0].value = JMP | 0x1000
    for i in range(0, len(image), 4):
        dut.u_sdram.memory[i // 4].value = int.from_bytes(image[i:i + 4], "big")
    dut.rst.value = 0


@cocotb.test()
async def test_sd_driver(dut):
    """Run compiled Forth drivers in SDRAM against a private SPI card image."""
    import os
    import shutil
    from pathlib import Path
    from tempfile import TemporaryDirectory
    from subprocess import run
    from cocotb.triggers import First, ValueChange, FallingEdge, RisingEdge, with_timeout
    from test.models.sdcard import SDCard

    root = Path(__file__).resolve().parents[1]
    with TemporaryDirectory() as td:
        disk = Path(td)/"test.img"
        original = os.environ.get("SD_IMAGE")
        if original:
            source = (root / original).resolve()
            assert source.stat().st_size == 64*1024*1024, "Expected a 64 MiB image"
            shutil.copyfile(source, disk)
        else:
            with disk.open("wb") as f:
                f.truncate(64*1024*1024)
            mkfs = shutil.which("mkfs.ext2") or shutil.which("mke2fs")
            if mkfs:
                run([mkfs, "-t", "ext2", "-q", "-F", "-b", "1024", "-I", "128", str(disk)], check=True)
            else:
                dut._log.warning("e2fsprogs missing, using synthetic sector with ext magic")
                with disk.open("r+b") as f:
                    f.seek(1080)
                    f.write(bytes.fromhex("53 EF"))
        card = SDCard(disk, writable=True)

        async def spi_model():
            while True:
                await First(ValueChange(dut.spi_sck), ValueChange(dut.spi_cs_n))
                bit = card.step(int(dut.spi_cs_n.value)&1, int(dut.spi_sck.value)&1,
                                int(dut.spi_mosi.value)&1)
                dut.spi_miso.value = 2 | bit

        await boot_driver(dut, "sd_driver.fth")
        cocotb.start_soon(spi_model())
        await with_timeout(RisingEdge(dut.Halt), 20, "ms")
        await FallingEdge(dut.clk)
        assert int(dut.dbg_tos.value) == 0x600d, (dut.dbg_pc.value, dut.dbg_tos.value)
        with disk.open("rb") as f:
            f.seek(1024)
            expected = bytes.fromhex("12345678")+f.read(512)[4:]
            f.seek(123*512)
            assert f.read(512) == expected


@cocotb.test()
async def test_forth_dma_irq(dut):
    """The actual Forth dispatcher must acknowledge a background copy from U mode."""
    from cocotb.triggers import FallingEdge, RisingEdge, with_timeout

    await boot_driver(dut, "dma_irq.fth")
    await with_timeout(RisingEdge(dut.Halt), 2, "ms")
    await FallingEdge(dut.clk)
    assert int(dut.dbg_tos.value) == 0x600d, (dut.dbg_pc.value, dut.dbg_tos.value)
    assert int(dut.dma_irq.value) == 0


@cocotb.test()
async def test_instruction_cycles(dut):
    code = [LIT, 10, DUP, ADD, DUP, DROP, CALL | 8, HALT, RET]
    if hasattr(__import__('compiler.isa', fromlist=['Opcode']).Opcode, 'LDL'):
        code[6:7] = [CALL | 12, 0x76ffffff, 0x75000000, 0x74000000, 0x76000001]
    await reset(dut)
    for i, word in enumerate(code):
        dut.u_ram.memory[i].value = word
    prev = 0
    for cycle in range(300):
        if int(dut.u_cu.mpc.value) == 0:
            dut._log.info(f"PC={int(dut.dbg_pc.value)} previous={cycle-prev}")
            prev = cycle
        if int(dut.Halt.value):
            assert int(dut.dbg_tos.value) == 20
            return
        await tick(dut)
    raise AssertionError("timeout")


@cocotb.test()
async def test_forth2_interpreter(dut):
    from pathlib import Path
    from compiler.interpreter import interpret
    import struct

    root = Path(__file__).resolve().parents[1]
    programs = [(root / "programs" / name).read_text(encoding="utf-8")
                for name in ("forth2.fth", "forth2_types.fth")]
    programs += [
        "#lang FORTH2\n10 20 30 40 0 sp! sload 55 sstore 1 sp! 66 sstore 3 sp! sload sp@",
        "#lang FORTH2\n0 sp! 77 sstore sload",
        "#lang FORTH2\n100 sp! 777 sstore sload sp@ lsp@",
        "#lang FORTH2\n: f 9 let a begin dup while 2 let b a b + drop 1- repeat a ; 5 f",
        "#lang FORTH2\n: f local cell a 77 a ! a @ ; f",
        "#lang FORTH2\n10 20 1 sp! 88 sstore 0 sp! 99 sstore sload",
    ]
    for src in programs:
        vm = interpret(src)
        await reset(dut)
        dut.tx_ready.value = 1
        for i,(w,) in enumerate(struct.iter_unpack(">I",to_bytes(translate(src)))):
            dut.u_ram.memory[i].value = w
        output = bytearray()
        for cycle in range(50000):
            if int(dut.tx_valid.value):
                output.append(int(dut.tx_data.value))
            if int(dut.Halt.value):
                break
            await tick(dut)
        else:
            raise AssertionError("timeout")
        check_stack(dut,*vm.stack)
        ds = dut.u_datapath.u_context_unit.data_stack
        assert int(ds.lsp.value) == vm.lsp == 256
        assert int(ds.esp.value) == vm.esp
        assert not int(dut.u_datapath.u_context_unit.error.value)
        assert output == vm.output
        dut._log.info(f"FORTH2 cycles={cycle}, stack={vm.stack}, UART={output!r}")


@cocotb.test()
async def test_forth2_context_image(dut):
    from cocotb.triggers import RisingEdge, with_timeout, FallingEdge

    await boot_driver(dut, "forth2_context.fth")
    await with_timeout(RisingEdge(dut.Halt), 20, "ms")
    await FallingEdge(dut.clk)
    check_stack(dut, MASK, MASK, 11, 22, 4, 254, 179, 44, 33, 1234, 5678)


@cocotb.test()
async def test_kernel_entry(dut):
    from cocotb.triggers import RisingEdge, with_timeout, FallingEdge

    await boot_driver(dut, "../../os/main.fth")
    await with_timeout(RisingEdge(dut.Halt), 100, "ms")
    await FallingEdge(dut.clk)
    assert int(dut.u_datapath.u_context_unit.error.value) == 0
    check_stack(dut)


@cocotb.test()
async def test_partial_and_callbacks(dut):
    from pathlib import Path
    from compiler.interpreter import interpret
    root = Path(__file__).resolve().parents[1]
    cases = [(root / "programs/vfs_demo.fth").read_text(encoding="utf-8")]
    for addr in [12000, 0x4400]:
        cases.append(f"""#lang FORTH2
        0x11223344 {addr//4} !
        0x1ac {addr+1} store8 0x1beef {addr+2} store16
        {addr} load8 {addr+1} load8 {addr} load16 {addr+2} load16 {addr//4} @
        """)
    cases += ["#lang FORTH2\n" + body for body in [
        "77 sp! ladj -1 0x11223344 stl 0 0x1aa 1021 sstore8 0xbeef 1022 sstore16 "
        "1020 sload16 1021 sload8 1022 sload16 ldl 0 ladj 1 sp@",
        "0x11223344 0xaa 1 sstore8 0 sload16",
        "0x11223344 9 0xff 2 sstore8 3 sload8",
        "0x11223344 8 9 0xabcd 2 sstore16 2 sload16",
        "0x11223344 3 sload8 0 sload8",
        ": f {: cell i -- byte :} local byte buf[12] 65 i buf[] ! i buf[] @ ; 5 f",
        ": add {: cell cell -- cell :} + ; 2 3 ' add execute",
    ]]
    for src in cases:
        vm = interpret(src)
        await reset(dut)
        for i, w in enumerate(compile_words(src)):
            dut.u_ram.memory[i].value = w
        for cycle in range(5000):
            if int(dut.Halt.value):
                break
            await tick(dut)
        else:
            raise AssertionError(src)
        dut._log.info(f"cycles={cycle} expected={vm.stack} code={src[:50]}")
        check_stack(dut, *vm.stack)
        ds = dut.u_datapath.u_context_unit.data_stack
        assert int(ds.esp.value) == vm.esp
        assert not int(dut.u_datapath.u_context_unit.error.value)


@cocotb.test()
async def test_partial_faults(dut):
    for body, expected in [("1024 sload8", [1024]), ("3 sload16", [3]),
                           ("42 1024 sstore8", [42,1024]), ("1 3 sstore16", [1,3]),
                           ("4 sstore8", [4])]:
        program = [LIT, 4, 0x7a000000, HALT] if body == "4 sstore8" else compile_words("#lang FORTH2\n" + body)
        await run_program(dut, program)
        assert int(dut.u_datapath.u_context_unit.error.value)
        check_stack(dut, *expected)


@cocotb.test()
async def test_partial_ram_alignment(dut):
    for op, cause in [(0x33000000, 13), (0x35000000, 15)]:
        program = [LIT, 9, CSR_WRITE | MTVEC, LIT, 42, LIT, 12001, op, NOP, HALT]
        await run_program(dut, program)
        check_trap(dut, cause, 7, 1)
        check_stack(dut, 42, 12001)


@cocotb.test()
async def test_partial_cycles(dut):
    from compiler.isa import Opcode

    for base in (12000, 0x4400, 1020):
        prefix = "s" if base == 1020 else ""
        program = compile_words(f"""#lang FORTH2
        ladj -1 42 {base} {prefix}store8 43 {base+2} {prefix}store16
        {base} {prefix}load8 {base+2} {prefix}load16 ladj 1""")
        await reset(dut)
        for i, word in enumerate(program):
            dut.u_ram.memory[i].value = word
        start = 0
        op = None
        elapsed = {}
        for cycle in range(500):
            if int(dut.u_cu.mpc.value) == 0:
                if op and op.name.endswith(("8", "16")):
                    elapsed[op.name] = cycle - start
                start = cycle
                op = Opcode(program[int(dut.dbg_pc.value)] >> 24)
            if int(dut.Halt.value):
                break
            await tick(dut)
        else:
            raise AssertionError(base)
        dut._log.info(f"byte address {base}: {elapsed}")
        check_stack(dut, 42, 43)
        assert len(elapsed) == 4
        read, write = {12000: (8, 7), 17408: (15, 14), 1020: (5, 6)}[base]
        for name, count in elapsed.items():
            assert count == (read if "LOAD" in name else write)
