import random

import cocotb
from cocotb.triggers import Timer
from itertools import product

@cocotb.test()
async def test_lut(dut):

   dut.opcode.value = 1
   await Timer(1, unit="ns")
   assert int(dut.MPC_OF_OPCODE.value) != 1 
