from pathlib import Path
from cocotb_tools.runner import get_runner, get_results

root = Path(__file__).resolve().parent

runner = get_runner("verilator")

runner.build(
    sources=[root / "adder.v"],
    hdl_toplevel="adder",
    build_dir=root / "sim_build_verilator",
    timescale=("1ns", "1ps"),
    waves=True,
)

results = runner.test(
    hdl_toplevel="adder",
    test_module="test_adder",
    test_dir=root,
    waves=True,
)

tests, failed = get_results(results)

if tests == 0 or failed:
    raise SystemExit(1)