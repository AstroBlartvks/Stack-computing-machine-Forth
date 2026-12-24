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


CONFIGS = {
    "universal/mux.v": [
        {
            "name": "mux2_32b",
            "top": "mux2",
            "parameters": {"WIDTH": 32},
            "test_filter": r"test_mux_2_.*$",
        },
        {
            "name": "mux4_1b",
            "top": "mux4",
            "parameters": {"WIDTH": 1},
            "test_filter": r"test_mux_4_.*$",
        },
    ],
}

def run_module(simulator, relative, test_file, sources, config):
    from cocotb_tools.runner import get_runner
    from xml.etree import ElementTree

    runner = get_runner(simulator)

    top = config["top"]
    name = config["name"]

    build_dir = (
        ROOT / "sim_build" / simulator / relative.parent / name
    )

    runner.build(
        sources=sources,
        defines={"SDRAM_SIM": 1},
        hdl_toplevel=top,
        parameters=config.get("parameters", {}),
        build_dir=build_dir,
        always=True,
        timescale=("1ns", "1ps"),
        waves=True,
        build_args=["-Wno-fatal"] if simulator == "verilator" else [],
    )

    sys.path.insert(0, str(test_file.parent))

    try:
        results = runner.test(
            hdl_toplevel=top,
            test_module=test_file.stem,
            test_filter=config.get("test_filter"),
            test_dir=build_dir,
            waves=True,
        )
    finally:
        sys.path.pop(0)

    tests = failed = 0

    for testcase in ElementTree.parse(results).iter("testcase"):
        if testcase.find("skipped") is not None:
            continue

        tests += 1

        if testcase.find("failure") is not None:
            failed += 1

    return tests, failed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--only",
        type=str,
        default=None,
        help="Запустить тесты только указанного модуля",
    )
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
        if args.only and source.stem != args.only:
            continue

        relative = source.relative_to(RTL)
        test_file = TEST / relative.with_suffix(".py")

        if not test_file.is_file():
            missing = test_file.relative_to(ROOT).as_posix()
            print(f"скип {relative.as_posix()} (нет теста {missing})")
            skipped += 1
            continue

        configs = CONFIGS.get(
            relative.as_posix(),
            [
                {
                    "name": relative.stem,
                    "top": relative.stem,
                }
            ],
        )

        for config in configs:
            name = config["name"]

            print(f"RUN  {name}", flush=True)

            try:
                tests, failures = run_module(
                    args.sim,
                    relative,
                    test_file,
                    sources,
                    config,
                )

            except ModuleNotFoundError as error:
                parser.exit(
                    1,
                    f"(install cocotb==2.0.1): {error}\n"
                )

            except (
                OSError,
                RuntimeError,
                ValueError,
                subprocess.CalledProcessError,
                SystemExit,
            ) as error:
                print(f"FAIL {name} ({error})")
                failed += 1
                continue

            if tests and not failures:
                print(f"PASS {name} ({tests} tests)")
                passed += 1
            else:
                print(
                    f"FAIL {name} "
                    f"({failures} failed out of {tests} tests)"
                )
                failed += 1

    print(
        f"RTL конфигурации: "
        f"{passed} passed, "
        f"{failed} failed, "
        f"{skipped} skipped"
    )

    return int(failed > 0 or passed == 0)


if __name__ == "__main__":
    sys.exit(main())
