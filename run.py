import argparse
from pathlib import Path
from xml.etree import ElementTree

from cocotb_tools.runner import get_runner
from compiler.translator import translate
from compiler.isa import to_bytes


ROOT = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument("source", type=Path)
    parser.add_argument("--input", default="")
    parser.add_argument("--max-cycles", type=int, default=100_000)
    parser.add_argument("--no-runtime", action="store_true")
    parser.add_argument("--waves", action="store_true")

    args = parser.parse_args()

    code = translate(
        args.source.read_text(encoding="utf-8"),
        source_path=args.source.resolve(),
        origin=0,
        include_runtime=not args.no_runtime,
    )

    binary = to_bytes(code)

    if len(binary) > 0xFE0 * 4:
        parser.error("Программа пересекает MMIO")

    build = ROOT / "sim_build" / (
        "run_waves" if args.waves else "run"
    )

    build.mkdir(parents=True, exist_ok=True)

    image = build / "program.bin"
    image.write_bytes(binary)

    sources = sorted(
        p for p in (ROOT / "rtl").rglob("*")
        if p.suffix in {".v", ".sv"}
    )

    runner = get_runner("verilator")

    runner.build(
        sources=sources,
        hdl_toplevel="main",
        build_dir=build,
        timescale=("1ns", "1ps"),
        waves=args.waves,
        always=False,
    )

    results = runner.test(
        hdl_toplevel="main",
        test_module="simulator",
        test_dir=build,
        waves=args.waves,
        extra_env={
            "PROGRAM_PATH": str(image),
            "FORTH_INPUT": args.input,
            "MAX_CYCLES": str(args.max_cycles),
        },
    )

    cases = list(ElementTree.parse(results).iter("testcase"))

    if not cases or any(
        c.find("failure") is not None
        or c.find("error") is not None
        or c.find("skipped") is not None
        for c in cases
    ):
        raise SystemExit(1)


if __name__ == "__main__":
    main()