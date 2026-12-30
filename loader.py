"""UDM: прямой запуск из BSRAM или загрузка FORT в SDRAM."""
import argparse
import struct
import time
from collections import deque
from pathlib import Path

CTRL, STAT, PC, TOS = 0x10000, 0x10004, 0x10008, 0x1000C
RX_D, RX_S, TX_D, TX_S = 0x10018, 0x1001C, 0x10020, 0x10024

ROOT = Path(__file__).resolve().parent
KERNEL_BASE = 0x1000  # слова
KERNEL_MAX_WORDS = 10240
BOOT_MAGIC = 0x464F5254
BOOT_READY, BOOT_OK = 0xAA, 0x55
ERRORS = {
    1: "неверная сигнатура",
    2: "неверный размер ядра",
    3: "точка входа вне образа",
    4: "не совпала контрольная сумма",
    5: "ошибка проверки SDRAM",
}


def compile_image(path, origin):
    from compiler.translator import translate
    from compiler.isa import to_bytes

    path = Path(path).resolve()
    code = translate(path.read_text(encoding="utf-8"), source_path=path,
                     origin=origin)
    return to_bytes(code)


def make_packet(binary, entry=KERNEL_BASE):
    if not binary or len(binary) % 4:
        raise ValueError("Нужен непустой образ из целых 32-битных слов")
    size = len(binary) // 4
    if size > KERNEL_MAX_WORDS:
        raise ValueError(f"{size} слов, максимум {KERNEL_MAX_WORDS}")
    if not KERNEL_BASE <= entry < KERNEL_BASE + size:
        raise ValueError("Точка входа вне образа")
    checksum = sum(word for word, in struct.iter_unpack(">I", binary)) & 0xFFFFFFFF
    return struct.pack(">4I", BOOT_MAGIC, size, entry, checksum) + binary


def connect(port, baud):
    # Для сборки образа и тестов не нужен pyserial.
    from vendor.udm.udm import udm

    class TimedUDM(udm):
        def connect(self, com_num, baudrate):
            super().connect(com_num, baudrate)
            self.ser.timeout = 3
            self.ser.write_timeout = 3

    return TimedUDM(port, baud)


def read_status(dev):
    status = dev.rd32(STAT)
    if status & 4:
        raise RuntimeError("Ошибка шины UDM")
    return status


def start_bsram(dev, binary):
    if not binary or len(binary) % 4 or len(binary) > 0x4000:
        raise ValueError("Неверный образ BSRAM, максимум 4096 слов")
    words = [w for w, in struct.iter_unpack(">I", binary)]
    dev.nrst()
    dev.wr32(CTRL, 0)
    if dev.rd32(CTRL) != 0:
        raise RuntimeError("CPU не вошёл в reset")
    dev.wrarr32(0, words)
    if dev.rdarr32(0, len(words)) != words:
        raise RuntimeError("Ошибка проверки BSRAM")
    read_status(dev)
    dev.wr32(CTRL, 1)


def expect(dev, expected, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        status = read_status(dev)
        if dev.rd32(TX_S) & 1:
            value = dev.rd32(TX_D)
            if value != expected:
                reason = ERRORS.get(value, "неожиданный ответ")
                raise RuntimeError(f"Boot 0x{value:02X}: {reason}")
            return
        if status & 2:
            raise RuntimeError(f"HALT до ответа 0x{expected:02X}")
        time.sleep(0.001)
    raise TimeoutError(f"Нет ответа 0x{expected:02X}")


def send_packet(dev, packet, timeout=30):
    # Тайм-аут без прогресса. Передача через UDM может занять минуты.
    expect(dev, BOOT_READY, timeout)
    print("BOOT_READY", flush=True)
    deadline = time.monotonic() + timeout
    for i, byte in enumerate(packet):
        while not (dev.rd32(RX_S) & 1):
            status = read_status(dev)
            if dev.rd32(TX_S) & 1:
                code = dev.rd32(TX_D)
                raise RuntimeError(f"Boot 0x{code:02X}: {ERRORS.get(code, 'ранний ответ')}")
            if status & 2:
                raise RuntimeError(f"HALT на байте {i}")
            if time.monotonic() >= deadline:
                raise TimeoutError(f"RX занят на байте {i}/{len(packet)}")
            time.sleep(0.001)
        dev.wr32(RX_D, byte)
        deadline = time.monotonic() + timeout
        if (i + 1) % 4096 == 0:
            print(f"{i + 1}/{len(packet)} байт", flush=True)
    expect(dev, BOOT_OK, timeout)
    print("BOOT_OK", flush=True)


def console(dev, input_text, timeout):
    incoming = deque(map(ord, input_text))
    deadline = time.monotonic() + timeout
    while timeout == 0 or time.monotonic() < deadline:
        status = read_status(dev)
        if incoming and not (status & 2) and dev.rd32(RX_S) & 1:
            dev.wr32(RX_D, incoming.popleft())
        if dev.rd32(TX_S) & 1:
            value = dev.rd32(TX_D)
            print(chr(value) if value <= 0x10FFFF else f"[0x{value:08X}]",
                  end="", flush=True)
        elif status & 2:
            print(f"\nHALT | PC={dev.rd32(PC)} | TOS={dev.rd32(TOS)}")
            return
        else:
            time.sleep(0.001)
    raise TimeoutError("CPU не выполнил HALT")


def run_hardware(binary, port, input_text="", baud=115200, timeout=30, *,
                 packet=None, boot_timeout=30):
    # Без packet сохраняется прежний интерфейс run.py.
    if not binary or len(binary) % 4 or len(binary) > 0x4000:
        raise ValueError("Неверный образ BSRAM, максимум 4096 слов")
    dev = connect(port, baud)
    try:
        start_bsram(dev, binary)
        if packet is not None:
            send_packet(dev, packet, boot_timeout)
        console(dev, input_text, timeout)
    except (Exception, KeyboardInterrupt):
        if dev.ser.is_open:
            try:
                dev.wr32(CTRL, 0)
            except Exception:
                pass
        raise
    finally:
        if dev.ser.is_open:
            dev.disconnect()


def main():
    parser = argparse.ArgumentParser(description="Загрузка Forth-ядра через UDM")
    parser.add_argument("source", type=Path, help="ядро .fth или готовый .bin с origin=0x4000")
    parser.add_argument("--boot", type=Path, default=ROOT / "os/boot.fth")
    parser.add_argument("--port", help="COM3 или /dev/ttyUSB0")
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--timeout", type=float, default=30, help="ожидание HALT, 0 без ограничения")
    parser.add_argument("--boot-timeout", type=float, default=30)
    parser.add_argument("--input", default="")
    parser.add_argument("--dry-run", action="store_true", help="только сборка и проверка размера")
    parser.add_argument("--output", type=Path, help="сохранить пакет с заголовком")
    args = parser.parse_args()
    if not args.dry_run and not args.port:
        parser.error("Укажи --port или --dry-run")
    if args.timeout < 0 or args.boot_timeout <= 0 or args.baud <= 0:
        parser.error("Проверь тайм-ауты и скорость")
    try:
        boot = compile_image(args.boot, 0)
        if not boot or len(boot) > 0x4000:
            raise ValueError("Загрузчик должен помещаться в BSRAM")
        if args.source.suffix.lower() == ".bin":
            kernel = args.source.read_bytes()
        else:
            kernel = compile_image(args.source, KERNEL_BASE * 4)
        packet = make_packet(kernel)
        magic, size, entry, checksum = struct.unpack_from(">4I", packet)
        print(f"BSRAM: {len(boot)//4}/4096 слов | SDRAM: {size}/{KERNEL_MAX_WORDS} слов")
        print(f"magic={magic:08X} entry={entry:08X} checksum={checksum:08X}")
        if args.output:
            if args.output.resolve() in (args.source.resolve(), args.boot.resolve()):
                parser.error("Выбери отдельный файл для пакета")
            args.output.write_bytes(packet)
        if not args.dry_run:
            run_hardware(boot, args.port, args.input, args.baud, args.timeout,
                         packet=packet, boot_timeout=args.boot_timeout)
    except (OSError, ValueError, RuntimeError, ImportError, struct.error) as error:
        parser.exit(1, f"Ошибка: {error}\n")


if __name__ == "__main__":
    main()
