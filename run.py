import argparse
import warnings
from pathlib import Path
from xml.etree import ElementTree

from compiler.translator import byte_printer, _compile_source, _TranslateError, write_image
from compiler.isa import to_bytes
from loader import (
    compile_image,
    make_packet,
    KERNEL_BASE,
)

ROOT = Path(__file__).resolve().parent


SDRAM_BASE = KERNEL_BASE * 4
SDRAM_SIZE = 8 * 1024 * 1024


def prepare_image(source, *, sdram=False, boot=False, runtime=True, origin=None, hardware=False):
    if sdram and (boot or hardware):
        raise ValueError("--sdram доступен только для прямого запуска в симуляторе")
    if sdram or boot:
        if origin is not None and origin != SDRAM_BASE:
            raise ValueError("Для этого режима требуется --org 0x4000")
        origin = SDRAM_BASE
    if source.suffix.lower() in (".bin", ".hxd"):
        binary = source.read_bytes()
        if not binary or len(binary) % 4:
            raise ValueError("Размер машинного образа должен быть кратен четырём байтам")
        if origin is None and len(binary) > SDRAM_BASE:
            raise ValueError("Для готового образа укажите --sdram или --org по адресу компоновки")
        origin = origin or 0
        output = range(0)
    else:
        text = source.read_text(encoding="utf-8")
        symbols = {}
        code, address = _compile_source(text, source.resolve(), symbols, origin, runtime)
        binary = to_bytes(code)
        if not hardware and origin is None and address == 0 and len(binary) > SDRAM_BASE:
            symbols.clear()
            with warnings.catch_warnings():
                warnings.simplefilter("ignore", UserWarning)
                code, address = _compile_source(text, source.resolve(), symbols, SDRAM_BASE, runtime)
            binary = to_bytes(code)
        origin = address
        output = byte_printer(code, symbols)
    if origin == 0:
        if len(binary) > SDRAM_BASE:
            raise ValueError("Образ больше 16 КиБ, соберите под --org 0x4000")
    elif origin < SDRAM_BASE or origin % 4 or origin + len(binary) > SDRAM_BASE + SDRAM_SIZE:
        raise ValueError("Образ не помещается в SDRAM или неверный адрес загрузки")
    elif hardware and not boot:
        raise ValueError("Для загрузки в SDRAM через UART нужен --boot")
    return binary, origin, output


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument("source", type=Path)
    parser.add_argument("--input", default="")
    parser.add_argument("--max-cycles", type=int, default=100_000_000)
    parser.add_argument("--no-runtime", action="store_true")
    parser.add_argument("--hxd", action="store_true", help="Сохранить образ без runtime и HEX-байты рядом с исходником")
    parser.add_argument("--waves", action="store_true")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--sdram", action="store_true", help="Прямой запуск из SDRAM в симуляторе")
    parser.add_argument("--org", type=lambda n: int(n, 0), help="Байтовый адрес компоновки")
    mode.add_argument("--boot", action="store_true", help="Загрузить программу в SDRAM через bootloader",)
    parser.add_argument("--port", default=None)
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--timeout", type=float, default=30)

    args = parser.parse_args()

    if args.sdram and args.org not in (None, SDRAM_BASE):
        parser.error("--sdram требует --org 0x4000")
    if args.hxd:
        if args.port or args.boot or args.source.suffix.lower() != ".fth":
            parser.error("--hxd требует исходник .fth без --boot и --port")
        try:
            code, address = _compile_source(
                args.source.read_text(encoding="utf-8"), args.source.resolve(), None,
                SDRAM_BASE if args.sdram else args.org, False,
            )
        except (OSError, _TranslateError) as exc:
            parser.error(str(exc))
        write_image(args.source.with_suffix(".hxd"), to_bytes(code), address, True)
        return

    packet = None

    try:
        binary, origin, output = prepare_image(
            args.source, sdram=args.sdram, boot=args.boot, runtime=not args.no_runtime,
            origin=args.org, hardware=bool(args.port),
        )
    except (ValueError, OSError, _TranslateError) as exc:
        parser.error(str(exc))
    direct = origin if not args.boot else 0
    if direct:
        print(f"SDRAM: {len(binary)} bytes, PC=0x{origin//4:X}", flush=True)

    if args.boot:
        try:
            packet = make_packet(binary)
        except ValueError as error:
            parser.error(str(error))

        print(f"Kernel: {len(binary) // 4} words")
        print(f"Packet: {len(packet)} bytes")

        # В BSRAM помещаем только загрузчик.
        binary = compile_image(ROOT / "os/boot.fth", 0)

        print(f"Bootloader: {len(binary) // 4} words")

    if args.port:
        from loader import run_hardware

        run_hardware(binary, args.port, args.input, args.baud, args.timeout, packet=packet)
        return

    from cocotb_tools.runner import get_runner

    build = ROOT / "sim_build" / (
        "run_waves" if args.waves else "run"
    )

    build.mkdir(parents=True, exist_ok=True)

    image = build / "program.bin"
    image.write_bytes(binary)

    packet_path = build / "kernel.bin"

    if packet is not None:
        packet_path.write_bytes(packet)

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
            "BYTE_OUTPUT_START": str(output.start),
            "BYTE_OUTPUT_END": str(output.stop),
            "DIRECT_ORIGIN": str(direct),
            "PROGRAM_PATH": str(image),
            "KERNEL_PATH": str(packet_path) if args.boot else "",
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