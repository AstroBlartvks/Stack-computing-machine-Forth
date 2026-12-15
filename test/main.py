import cocotb
from cocotb.triggers import Timer


NOP   = 0x00000000
HALT  = 0x01000000
LIT   = 0x10000000
ADD   = 0x20000000
SUB   = 0x21000000
LOAD  = 0x30000000
STORE = 0x31000000
JMP   = 0x40000000
JZ    = 0x41000000
CALL  = 0x42000000
RET   = 0x43000000
IN_PORT    = 0xFE0
IN_STATUS  = 0xFE1
OUT_PORT   = 0xFE2
OUT_STATUS = 0xFE3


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
    assert int(dut.u_datapath.u_returnstack.RSP.value) == 0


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
