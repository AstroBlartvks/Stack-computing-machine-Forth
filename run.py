import argparse
from pathlib import Path
from xml.etree import ElementTree

from compiler.translator import translate
from compiler.isa import to_bytes


ROOT = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument("source", type=Path)
    parser.add_argument("--input", default="")
    parser.add_argument("--max-cycles", type=int, default=100_000_000)
    parser.add_argument("--no-runtime", action="store_true")
    parser.add_argument("--waves", action="store_true")
    parser.add_argument("--port", default=None)
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--timeout", type=float, default=30)

    args = parser.parse_args()

    code = translate(
        args.source.read_text(encoding="utf-8"),
        source_path=args.source.resolve(),
        origin=0,
        include_runtime=not args.no_runtime,
    )

    binary = to_bytes(code)

    if len(binary) > 0x1000 * 4:
        parser.error("Программа превышает 16 КиБ BSRAM")

    if args.port:
        from loader import run_hardware

        run_hardware(
            binary,
            args.port,
            args.input,
            args.baud,
            args.timeout,
        )
        return

    from cocotb_tools.runner import get_runner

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
        defines={"SDRAM_SIM": 1},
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