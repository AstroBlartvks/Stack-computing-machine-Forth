
"""ForthDoc: автономный справочник по исходникам Forth32."""

import argparse
from bisect import bisect_right
from html import escape as h
from pathlib import Path
import re
import sys
import webbrowser

HERE = Path(__file__).resolve().parent

TOKEN = re.compile(
    r'\\[^\n]*|\([^)]*(?:\)|$)|'
    r'(?:[sS]|\.)"[^"]*(?:"|$)|'
    r'"[^"\n]*(?:"|$)|\S+'
)

KINDS = {
    ':': 'Слово',
    'struct': 'Структура',
    'variable': 'Переменная',
    'constant': 'Константа',
    '#define': 'Константа',
    'static_string': 'Строка'
}


def parse(source):
    starts = [0] + [
        m.end() for m in re.finditer('\n', source)
    ]

    tokens = [
        (m[0], m.start(), m.end(),
         bisect_right(starts, m.start()))
        for m in TOKEN.finditer(source)
    ]

    i = 0

    while i < len(tokens):
        op, start, _, line = tokens[i]
        i += 1

        if op not in KINDS or i >= len(tokens):
            continue

        name, _, end, last = tokens[i]

        if name.startswith(('\\', '(')):
            continue

        i += 1
        sig, desc, examples = '', [], []

        if (
            op == ':'
            and i < len(tokens)
            and tokens[i][0].startswith('(')
            and '--' in tokens[i][0]
        ):
            sig = ' '.join(tokens[i][0].split())
            last = tokens[i][3] + tokens[i][0].count('\n')
            end = tokens[i][2]
            i += 1

        if op not in (':', 'struct'):
            if (
                op == 'constant'
                and i >= 3
                and tokens[i - 3][3] == line
            ):
                start = tokens[i - 3][1]

            while (
                i < len(tokens)
                and tokens[i][3] == line
                and not tokens[i][0].startswith('\\')
                and tokens[i][0] not in KINDS
            ):
                end = tokens[i][2]
                i += 1

        while (
            i < len(tokens)
            and tokens[i][0].startswith('\\')
            and tokens[i][3] <= last + 1
        ):
            raw, _, _, last = tokens[i]
            text = raw.lstrip('\\').strip()

            ex = re.match(
                r'(?:пример\s*:|example\s*:|'
                r'@example\b|API\s*:)\s*(.*)',
                text,
                re.I
            )

            if ex:
                examples.append(ex[1])
            elif text:
                desc.append(text)

            i += 1

        status = ''

        if op in (':', 'struct'):
            stop = ';' if op == ':' else 'endstruct'
            body = False

            while (
                i < len(tokens)
                and tokens[i][0] not in (stop, ':')
            ):
                t = tokens[i][0]
                body |= not t.startswith(('\\', '('))
                i += 2 if t in ("'", '[char]') else 1

            if i < len(tokens) and tokens[i][0] == stop:
                end = tokens[i][2]
                i += 1

                if op == ':' and not body:
                    status = 'Заглушка'
            else:
                status = 'Нет ' + stop
                end = (
                    tokens[i][1]
                    if i < len(tokens)
                    else len(source)
                )

        yield dict(
            kind=KINDS[op],
            name=name,
            sig=sig,
            desc=' '.join(desc),
            examples=examples,
            code=source[start:end].strip(),
            line=line,
            status=status
        )


def card(item, key, module):
    title = h(item['name'])

    sig = h(
        item['sig']
        or (
            'без сигнатуры'
            if item['kind'] == 'Слово'
            else ''
        )
    )

    status = item['status']
    badge = '<em>' + h(status) + '</em>' if status else ''

    info = h(item['desc'])

    if item['kind'] == 'Слово' and not info:
        info = '<span>Описание отсутствует</span>'

    examples = ''.join(
        '<pre class="sample"><code>'
        + h(ex)
        + '</code></pre>'
        for ex in item['examples']
    )

    code = '<pre><code>' + h(item['code']) + '</code></pre>'

    if item['kind'] == 'Слово':
        code = (
            '<details><summary>Исходный код</summary>'
            + code
            + '</details>'
        )

    return f"""
    <article
        id="{key}"
        data-module="{h(module)}"
        data-kind="{item['kind']}"
        data-stub="{int(status == 'Заглушка')}"
    >
        <div class="meta">
            {item['kind']} {badge}
            <a href="#{key}">
                {h(module)} · {item['line']} #
            </a>
        </div>

        <h3>{title} <small>{sig}</small></h3>

        {('<p>' + info + '</p>') if info else ''}
        {examples}
        {code}
    </article>
    """


def render_tree(tree):
    result = []

    for name, value in sorted(
        tree.items(),
        key=lambda x: (
            not isinstance(x[1], dict),
            x[0].lower()
        )
    ):
        if isinstance(value, dict):
            result.append(
                '<details class="nav-folder" open>'
                f'<summary>{h(name)}/</summary>'
                '<div class="nav-children">'
                f'{render_tree(value)}'
                '</div>'
                '</details>'
            )
        else:
            key, count = value

            result.append(
                f'<a href="#{key}">'
                f'{h(name)}'
                f'<b>{count}</b>'
                '</a>'
            )

    return ''.join(result)


def render(root):
    root = Path(root).resolve()

    if root.is_file():
        paths = [root]
    else:
        paths = sorted(
            p for p in root.rglob('*')
            if p.is_file()
            and p.suffix.lower() == '.fth'
        )

    if not paths:
        raise ValueError(
            'Нет файлов .fth в ' + str(root)
        )

    tree = {}
    sections = []

    total = 0
    words = 0
    modules = 0

    for path in paths:
        rel = (
            path.name
            if root.is_file()
            else path.relative_to(root).as_posix()
        )

        source = path.read_text(encoding='utf-8-sig')
        items = list(parse(source))

        key = 'm-' + rel.encode().hex()

        parts = rel.split('/')
        node = tree

        for folder in parts[:-1]:
            node = node.setdefault(folder, {})

        node[parts[-1]] = (key, len(items))

        cards = []
        seen = {}

        for item in items:
            name = item['name']

            seen[name] = seen.get(name, 0) + 1

            anchor = (
                key
                + '-'
                + name.encode().hex()
                + '-'
                + str(seen[name])
            )

            cards.append(
                card(item, anchor, rel)
            )

            words += item['kind'] == 'Слово'

        total += len(cards)
        modules += 1

        content = ''.join(cards)

        if not items:
            content = (
                '<p>Определения не найдены</p>'
                '<pre><code>'
                + h(source)
                + '</code></pre>'
            )

        sections.append(
            f'<section id="{key}">'
            f'<h2>{h(rel)}</h2>'
            f'{content}'
            '</section>'
        )

        print(f'  {rel}: {len(items)} определений')

    template = (HERE / 'page.html').read_text(
        encoding='utf8'
    )

    data = dict(
        nav=render_tree(tree),
        sections=''.join(sections),
        total=str(total),
        modules=str(modules),
        words=str(words)
    )

    page = re.sub(
        r'@@(\w+)@@',
        lambda m: data.get(m[1], m[0]),
        template
    )

    styles = """
    <style>
        .nav-folder {
            margin: 4px 0;
        }

        .nav-folder > summary {
            cursor: pointer;
            padding: 6px 8px;
            font-weight: 600;
            user-select: none;
        }

        .nav-children {
            margin-left: 12px;
            padding-left: 8px;
            border-left: 1px solid #8884;
        }

        .nav-children a {
            display: flex;
            justify-content: space-between;
        }

        .nav-folder > summary:hover {
            background: #8881;
            border-radius: 4px;
        }
    </style>
    """

    if '</head>' in page:
        page = page.replace(
            '</head>',
            styles + '</head>',
            1
        )
    else:
        page = styles + page

    print()
    print(f'Модулей: {modules}')
    print(f'Определений: {total}')
    print(f'Слов: {words}')

    return page


def main():
    parser = argparse.ArgumentParser(
        description=__doc__
    )

    parser.add_argument(
        'source',
        nargs='?',
        type=Path,
        default=HERE.parent.parent / 'os'
    )

    parser.add_argument(
        '-o',
        '--output',
        type=Path,
        default=HERE / 'build' / 'index.html'
    )

    parser.add_argument(
        '--open',
        action='store_true',
        help='Открыть результат в браузере'
    )

    args = parser.parse_args()

    try:
        if (
            args.output.suffix.lower()
            not in ('.html', '.htm')
            or args.output.resolve()
            == args.source.resolve()
        ):
            raise ValueError(
                'Для результата укажи отдельный файл .html'
            )

        print(f'Исходники: {args.source.resolve()}')
        print()

        page = render(args.source)

        args.output.parent.mkdir(
            exist_ok=True,
            parents=True
        )

        args.output.write_text(
            page,
            encoding='utf8'
        )

        print()
        print(f'Готово: {args.output.resolve()}')

        if args.open:
            webbrowser.open(
                args.output.resolve().as_uri()
            )

    except (OSError, ValueError) as err:
        print(
            'ForthDoc:',
            err,
            file=sys.stderr
        )
        return 1

    return 0


if __name__ == '__main__':
    sys.exit(main())
