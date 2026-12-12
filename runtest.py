"""cocotb тесты спаренные с Verilog/SystemVerilog файлами в rtl/.
"""

import argparse
import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parent
RTL = ROOT / "rtl"
TEST = ROOT / "test"


def run_module(simulator, relative, test_file, sources):
    from cocotb_tools.runner import get_results, get_runner

    runner = get_runner(simulator)
    build_dir = ROOT / "sim_build" / simulator / relative
    runner.build(
        sources=sources,
        hdl_toplevel=relative.stem,
        build_dir=build_dir,
        always=True,
        timescale=("1ns", "1ps"),
        waves=True,
    )

    sys.path.insert(0, str(test_file.parent))
    try:
        results = runner.test(
            hdl_toplevel=relative.stem,
            test_module=test_file.stem,
            test_dir=build_dir,
            waves=True,
        )
    finally:
        sys.path.pop(0)
    return get_results(results)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--sim",
        choices=("verilator", "icarus"),
        default=os.environ.get("SIM", "verilator"),
        help="симулятор для запуска тестов",
    )
    args = parser.parse_args()
    if args.sim not in ("verilator", "icarus"):
        parser.error(f"версия симулятора не поддерживается: {args.sim}")

    sources = sorted(
        source
        for source in RTL.rglob("*")
        if source.is_file() and source.suffix in {".v", ".sv"}
    )
    passed = failed = skipped = 0

    for source in sources:
        relative = source.relative_to(RTL)
        test_file = TEST / relative.with_suffix(".py")
        if not test_file.is_file():
            missing = test_file.relative_to(ROOT).as_posix()
            print(f"скип {relative.as_posix()} (нет теста {missing})")
            skipped += 1
            continue

        print(f"RUN  {relative.as_posix()}", flush=True)
        try:
            tests, failures = run_module(args.sim, relative, test_file, sources)
        except ModuleNotFoundError as error:
            parser.exit(1, f"(install cocotb==2.0.1): {error}\n")
        except (OSError, RuntimeError, ValueError, subprocess.CalledProcessError, SystemExit) as error:
            print(f"FAIL {relative.as_posix()} ({error})")
            failed += 1
            continue

        if tests and not failures:
            print(f"PASS {relative.as_posix()} ({tests} tests)")
            passed += 1
        else:
            print(f"FAIL {relative.as_posix()} ({failures} failed out of {tests} tests)")
            failed += 1

    print(f"RTL модули: {passed} passed, {failed} failed, {skipped} skipped")
    return int(failed > 0 or passed == 0)


if __name__ == "__main__":
    sys.exit(main())
