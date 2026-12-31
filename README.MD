[![RTL Tests](https://github.com/AstroBlartvks/Stack-computing-machine-Forth/actions/workflows/ci.yml/badge.svg?branch=develop)](https://github.com/AstroBlartvks/Stack-computing-machine-Forth/actions/workflows/ci.yml)
[![Forth Lint](https://github.com/AstroBlartvks/Stack-computing-machine-Forth/actions/workflows/forth-lint.yml/badge.svg?branch=develop)](https://github.com/AstroBlartvks/Stack-computing-machine-Forth/actions/workflows/forth-lint.yml)
[![ForthDoc](https://github.com/AstroBlartvks/Stack-computing-machine-Forth/actions/workflows/forthdoc.yml/badge.svg?branch=develop)](https://github.com/AstroBlartvks/Stack-computing-machine-Forth/actions/workflows/forthdoc.yml)

Релиз версии 0.1.0 - 21.12.2026
На квартусе имплементацию для Cyclone IV FPGA - 21.12.2026
Разработка ОС началась 25.12.2026

[API для разработки на ОС](https://astroblartvks.github.io/Stack-computing-machine-Forth/)

# Stack Computing Machine - Forth

Проект аппаратной реализации стекового процессора из
[lab4-csa](https://github.com/AstroBlartvks/lab4-csa/tree/main)
на Verilog с использованием cocotb и Verilator.

## Схема процессора

- Красный - не реализовано.
- Зелёный - реализовано.
- Жёлтый - реализовано частично.


![CPU-sheme](scheme/scheme.drawio.svg)


## Текущее состояние

- 32-битная стековая архитектура.
- Микропрограммное устройство управления.
- Словная адресация памяти.
- Аппаратное умножение и деление.
- Ввод и вывод через MMIO.
- Загрузка программ через UDM и UART.
- Транслятор языка Forth.
- Режимы симуляции и аппаратного исполнения.

# Туду

## 1. Реализация процессорного ядра

- [x] ALU
- [x] MUL
- [x] Divider
- [x] MDU
- [x] Data Stack
- [x] Return Stack
- [x] DataPath
- [x] Control Unit
- [x] MPROGRAM
- [x] LUT
- [x] RAM
- [x] MMIO
- [x] Address Decoder
- [x] Memory MUX
- [x] Stall MUX
- [x] Объединение модулей в main.v

## 2. Верификация

- [x] Настройка Verilator и Dev Container
- [x] Автоматизация тестирования (runtest.py)
- [x] Модульные тесты ALU
- [x] Модульные тесты MUL
- [x] Модульные тесты Divider
- [x] Модульные тесты MDU
- [x] Модульные тесты стеков
- [x] Модульные тесты DataPath
- [x] Модульные тесты CU и LUT
- [x] Модульные тесты RAM и MMIO
- [x] Модульные тесты Address Decoder
- [x] Тесты MUX2 и MUX4
- [x] Тесты extTo32

### Интеграционные тесты ISA

- [x] NOP
- [x] HALT
- [x] LIT
- [x] DUP
- [x] DROP
- [x] SWAP
- [x] OVER
- [x] ADD
- [x] SUB
- [x] MUL
- [x] DIV
- [x] MOD
- [x] EQ
- [x] LT
- [x] GT
- [x] AND
- [x] OR
- [x] INVERT
- [x] SHL
- [x] SHR
- [x] SAR
- [x] LOAD
- [x] STORE
- [x] JMP
- [x] JZ
- [x] CALL
- [x] RET
- [x] EXECUTE
- [x] TO_R
- [x] R_FROM
- [x] R_FETCH

### Дополнительные интеграционные тесты

- [x] Вложенные CALL/RET
- [x] JZ с выполнением перехода
- [x] JZ без выполнения перехода
- [x] LOAD/STORE в RAM
- [x] MMIO RX/TX
- [x] MMIO STATUS
- [x] TX handshake
- [x] Переполнение и опустошение стеков
- [x] Обращение по недопустимому адресу
- [x] Reset во время исполнения программы
- [x] Исполнение программы с циклом
- [x] Исполнение рекурсивной программы

## 3. Транслятор и программное обеспечение

- [x] Перенос транслятора из lab4-csa
- [x] Проверка соответствия адресации транслятора и RTL
- [x] Проверка соответствия опкодов RTL
- [x] Исключение неподдерживаемых инструкций
- [x] Адаптация адресов MMIO
- [x] Генерация HEX-файла
- [x] Генерация бинарного образа программы
- [x] Исполнение скомпилированных программ в cocotb
- [x] Сравнение результатов Python-модели и RTL
- [x] Реализация simulator.py
- [x] Реализация run.py
- [x] Реализация loader.py
- [x] Поддержка структур данных (struct)
- [x] Поддержка циклов
- [x] Поддержка рекурсии
- [x] Поддержка ввода и вывода
- [x] Расширение VS Code для Forth

### Демонстрационные программы

- [x] Hello World
- [x] Arithmetic
- [x] Echo
- [x] Loop
- [x] Factorial
- [x] Struct

## 4. Аппаратный интерфейс UDM

- [x] Подключение UART RX
- [x] Подключение UART TX
- [x] Подключение UDM Controller
- [x] Подключение Python-библиотеки UDM
- [x] Реализация Debug Bridge
- [x] Реализация карты управляющих регистров
- [x] Преобразование байтовых адресов UDM в словные
- [x] Внешний доступ к RAM
- [x] Загрузка машинного кода
- [x] Проверка загрузки обратным чтением RAM
- [x] Управление сбросом и запуском CPU
- [x] Получение состояния HALT
- [x] Чтение регистров PC, TOS, NOS и TORS
- [x] Обмен данными через MMIO
- [x] Запрет доступа к RAM во время исполнения
- [x] Обработка ошибок системной шины

### Верификация аппаратного интерфейса

- [x] Тесты UART RX
- [x] Тесты UART TX
- [x] Тесты автоматического определения скорости UART
- [x] Тесты UDM Controller
- [x] Тесты forth_soc_bus
- [x] Тесты forth_soc
- [x] Проверка чтения и записи RAM через UART
- [x] Исполнение программы, загруженной через UART
- [x] Проверка ввода и вывода через UART
- [x] Тест Python-загрузчика с имитацией последовательного порта
- [x] Тесты тайм-аутов и ошибок UDM
- [x] Тесты аппаратного сброса top.v

## 5. Верхнеуровневые модули

- [x] main.v
- [x] debug_bridge.v
- [x] forth_soc_bus.v
- [x] forth_soc.v
- [x] top.v
- [x] Синхронизация внешнего UART RX
- [x] Синхронизация аппаратного сброса

## 6. CI/CD

- [x] Настройка GitHub Actions
- [x] Автоматическая сборка Docker-окружения
- [x] Автоматический запуск RTL-тестов
- [x] Сохранение логов тестирования
- [x] Проверка pull requests
- [x] Добавление статуса CI в README
- [x] Фиксация версии Verilator

## 7. Синтез и запуск на FPGA

### FPGA (Quartus)

- [x] Создание проекта Quartus
- [x] Выбор модели FPGA
- [x] Добавление RTL-исходников
- [x] Назначение top.v
- [x] Назначение физических выводов
- [x] Настройка тактовой частоты
- [x] Создание SDC constraints
- [x] Синтез
- [x] Place & Route
- [x] Проверка использования LUT, FF и BRAM
- [x] Проверка Timing Analysis
- [x] Программирование FPGA

### Проверка реального оборудования

- [x] Установление соединения через UDM
- [x] Чтение и запись RAM
- [x] Загрузка программы через USB-UART
- [x] Исполнение арифметической программы
- [x] Hello World
- [x] Echo
- [x] Factorial

### Tang Nano 20K (Gowin)

- [ ] Создание проекта Gowin
- [ ] Настройка физических выводов (CST)
- [ ] Настройка тактовой частоты
- [ ] Синтез
- [ ] Place & Route
- [ ] Проверка Timing Analysis
- [ ] Программирование FPGA
- [ ] Проверка совместимости с loader.py
- [ ] Исполнение демонстрационных программ

## Privileged Architecture

- [x] Machine Mode
- [x] User Mode
- [x] MSTATUS
- [x] MEPC
- [x] MTVEC
- [x] MCAUSE
- [x] MSCRATCH
- [x] ECALL
- [x] MRET
- [x] CSR_READ
- [x] CSR_WRITE
- [x] Illegal Instruction
- [x] Адаптация транслятора
- [x] Проверка ECALL в симуляции
- [x] Обновление тестов LUT и Datapath
- [x] Добавление интеграционных тестов CSR и ECALL в репозиторий
- [x] Диспетчер системных вызовов
- [x] Соглашение о передаче аргументов (ABI)
- [x] Первая пользовательская программа
- [x] Защита памяти
- [x] MMU

### Экспериментальные расширения

- [x] Cache
- [x] MMU
- [x] TLB
- [x] Virtual Memory
- [x] Прерывания
- [x] Обработка аппаратных исключений

## 9. Документация

- [x] Схема процессорного ядра
- [ ] Актуализация схемы с учётом MDU
- [ ] Структурная схема всей SoC
- [ ] Описание архитектуры
- [ ] Описание ISA
- [ ] Описание микрокода
- [ ] Описание управляющих сигналов
- [ ] Описание карты памяти CPU
- [ ] Описание MMIO
- [ ] Описание регистров Debug Bridge
- [ ] Описание взаимодействия с UDM
- [ ] Инструкция по запуску симуляции
- [ ] Инструкция по аппаратной загрузке программ
- [ ] Инструкция по прошивке FPGA
- [ ] Результаты синтеза и тестирования
- [ ] Указание используемых сторонних библиотек и лицензий

## Справочник ОС Forth32

[ForthDoc на GitHub Pages](https://astroblartvks.github.io/Stack-computing-machine-Forth/) содержит описания слов из `os/` и вложенных каталогов.
Для локальной генерации выполните из корня проекта с Python 3.12:

```bash
python tools/forthdoc os -o build/forthdoc/index.html
```

Откройте `build/forthdoc/index.html` в браузере. Описания и примеры ForthDoc
берёт из двух строк комментариев после сигнатуры слова.

При push в `develop` и `main`, при pull request и ручном запуске ForthDoc
проверяет генератор и собирает справочник из исходников текущего запуска.
HTML доступен в разделе **Artifacts** под именем `forthdoc`.
GitHub Pages обновляется только при push в `develop` или ручном запуске из `develop`.

## Линтер и форматирование

Проект использует CSA Forth. Требуется Node.js 18+.

```bash
node tools/csa-forth/cli.js os                 # Проверка кода
node tools/csa-forth/cli.js --errors-only os   # Только ошибки
node tools/csa-forth/cli.js --check-format os  # Проверка оформления
node tools/csa-forth/cli.js --write os         # Автоформатирование
node tools/csa-forth/cli.js --fail-on-stubs os # Запрет заглушек
```

Вместо `os` можно указать отдельный `.fth` файл.

Для проверки форматирования из корня проекта выполните
`node tools/csa-forth/cli.js --check-format os`. В GitHub Actions Forth Lint
запускает обе проверки на Node.js 22, даже если форматирование не прошло.
Ошибки форматирования и линтера приводят к сбою проверки. Предупреждения
и подсказки, включая W009 для заглушек, остаются в журнале.

### VS Code

Установите расширение CSA Forth из VSIX.

| Комбинация | Действие |
|---|---|
| `Shift+Alt+F` | Форматирование |
| `Ctrl+Shift+M` | Диагностика |
| `Ctrl+.` | Быстрое исправление |
| `Ctrl+Alt+Shift+S` | Визуализация стека |
| `Alt+F2` | Именование значений стека |
| `F2` | Переименование символов |

[Стандарт оформления кода](tools/csa-forth/coding_style.md)

## 10. Запуск

### Тестирование RTL

    python runtest.py

### Симуляция программы

    python run.py programs/hello.fth

### Симуляция с входными данными

    python run.py programs/echo.fth --input "ABC"

### Симуляция с временными диаграммами

    python run.py programs/hello.fth --waves

### Аппаратное исполнение

    python run.py programs/hello.fth --port COM3

### Для генерации схем по верилогу

#### graphviz
apt-get update && apt-get install -y graphviz
python3 build_scheme.py

debugfs -w \
    -R "write disk/hello.txt /hello.txt" \
    disk/disk.img


| Источник | Что использовано в Forth32 |
|---|---|
| [xv6, proc.h](https://github.com/mit-pdos/xv6-riscv/blob/riscv/kernel/proc.h) и [proc.c](https://github.com/mit-pdos/xv6-riscv/blob/riscv/kernel/proc.c) | Структура Proc, parent, allocpid, allocproc, freeproc, состояния, поиск детей и ожидание завершения. В xv6 используется массив процессов, здесь предложен общий список. |
| [Linux, sched/core.c](https://github.com/torvalds/linux/blob/master/kernel/sched/core.c) и [sched/rt.c](https://github.com/torvalds/linux/blob/master/kernel/sched/rt.c) | Очередь выполнения, разделение выбора задачи и переключения контекста, названия enqueue_task, dequeue_task, pick_next_task и идея кванта Round Robin. Сигнатуры упрощены для Forth. |
| Forth32, `rtl/main.v`, `rtl/datapath/context_unit.v`, `os/constants.fth` | Банк ядра, MCTX, регистры CTX, два аппаратных стека. Выгрузка банков по LRU - предложение для этой архитектуры. |