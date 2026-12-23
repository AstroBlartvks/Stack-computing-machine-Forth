#!/usr/bin/env python3
"""RTL -> JSON, DOT, SVG и редактируемые символы diagrams.net.
Python 3.10+, только стандартная библиотека. SVG без Graphviz.
Запуск: python build.py [--root PATH]
"""
import argparse
import base64
import html
import json
import re
import xml.etree.ElementTree as ET
import zlib
from urllib.parse import quote
from pathlib import Path

ID = r'[A-Za-z_$][\w$]*'
LEX = re.compile(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/', re.S)
TOKEN = re.compile(r'"(?:\\.|[^"\\])*"|[()\[\]{},]')
IGNORE = set(('if else for while repeat forever case casex casez endcase always '
              'always_comb always_ff always_latch initial assign deassign wire reg logic '
              'input output inout parameter localparam integer genvar generate endgenerate '
              'begin end function endfunction task endtask module endmodule return wait '
              'disable force release signed unsigned posedge negedge specify endspecify '
              'automatic static real time bit byte shortint int longint').split())
FONT = 'Arial'
ROW = 30
FIRST = 86
PAD = 30
CENTER_MIN = 200
DESCRIPTION = "Название модуля\nОписание"


def clean(source):
    """Удаляем комментарии, сохраняя строковые литералы."""
    return LEX.sub(lambda m: m[0] if m[0].startswith('"') else ' ', source)


def balanced(s, start):
    """Читаем вложенные круглые, квадратные и фигурные скобки."""
    pairs = {'(': ')', '[': ']', '{': '}'}
    if start >= len(s) or s[start] not in pairs:
        raise ValueError('Ожидалась открывающая скобка')
    stack = []
    for m in TOKEN.finditer(s, start):
        t = m[0]
        if t in pairs:
            stack.append(pairs[t])
        elif t in pairs.values():
            if not stack or stack.pop() != t:
                raise ValueError('Несогласованные скобки')
            if not stack:
                return s[start+1:m.start()], m.end()
    raise ValueError('Незакрытые скобки')


def split(s, keep_empty=False):
    """Разбиваем только по запятым верхнего уровня."""
    parts, depth, start = [], 0, 0
    for m in TOKEN.finditer(s):
        if m[0] in ('(', '[', '{'):
            depth += 1
        elif m[0] in (')', ']', '}'):
            depth -= 1
        elif m[0] == ',' and depth == 0:
            parts.append(s[start:m.start()].strip())
            start = m.end()
    parts.append(s[start:].strip())
    return parts if keep_empty and s.strip() else [p for p in parts if p]


def skip(s, i):
    while i < len(s) and s[i].isspace():
        i += 1
    return i


def parameters(s):
    out = []
    for p in split(s):
        m = re.search(r'(' + ID + r')\s*=\s*(.+)$', p, re.S)
        if m:
            out.append({'name': m[1], 'value': m[2].strip()})
    return out


def ports(s):
    out, direction, width = [], None, ''
    for p in split(s):
        m = re.match(r'(input|output|inout)\b', p)
        if m:
            direction, width = m[1], ''
            p = p[m.end():].strip()
        p = re.sub(r'^(?:(?:wire|reg|logic|signed|unsigned|tri|integer|bit)\s+)+', '', p)
        if p.startswith('['):
            _, end = balanced(p, 0)
            width, p = p[:end], p[end:].strip()
        m = re.match(ID, p)
        if m and direction:
            out.append({'name': m[0], 'direction': direction, 'width': width})
    return out


def connections(s):
    out = {}
    for i, p in enumerate(split(s, keep_empty=True)):
        m = re.match(r'\.(' + ID + r')\s*\(', p)
        if m:
            value, _ = balanced(p, m.end()-1)
            out[m[1]] = value.strip()
        else:
            out[str(i)] = p
    return out


def instances(body):
    """Распознаём декларации экземпляров; логику не синтезируем."""
    # Убираем строки и определения функций/задач при поиске кандидатов.
    body = re.sub(r'\b(function|task)\b.*?\bend\1\b', ' ', body, flags=re.S)
    # Не ищем имена внутри строк, но сохраняем исходные выражения соединений.
    mask = re.sub(r'"(?:\\.|[^"\\])*"', lambda m: ' '*len(m[0]), body)
    pattern = re.compile(r'(?<![\w$.])(' + ID + r')(?=\s*#|\s+' + ID + r'\s*\()')
    out, pos = [], 0
    while (m := pattern.search(mask, pos)):
        pos = m.end()
        if m[1] in IGNORE:
            continue
        i = skip(body, pos)
        try:
            if body[i:i+1] == '#':
                i = skip(body, i+1)
                if body[i:i+1] != '(':
                    continue
                _, i = balanced(body, i)
                i = skip(body, i)
            found = []
            while True:
                n = re.match(r'(' + ID + r')\s*\(', body[i:])
                if not n or n[1] in IGNORE:
                    break
                value, end = balanced(body, i+n.end()-1)
                found.append({'type': m[1], 'name': n[1],
                              'connections': connections(value)})
                i = skip(body, end)
                if body[i:i+1] == ';':
                    out.extend(found)
                    pos = i+1
                    break
                if body[i:i+1] != ',':
                    break
                i = skip(body, i+1)
        except ValueError:
            continue
    return out


def parse(source, file):
    source = clean(source)
    mask = re.sub(r'"(?:\\.|[^"\\])*"', lambda m: ' '*len(m[0]), source)
    for m in re.finditer(r'\bmodule\s+(' + ID + r')\b(.*?)\bendmodule\b', mask, re.S):
        name = m[1]
        s = source[m.start(2):m.end(2)]
        i = skip(s, 0)
        params, pp, raw_ports = [], [], ''
        if s[i:i+1] == '#':
            raw, i = balanced(s, skip(s, i+1))
            params = parameters(raw)
            i = skip(s, i)
        if s[i:i+1] == '(':
            raw_ports, i = balanced(s, i)
            pp = ports(raw_ports)
            i = skip(s, i)
        if s[i:i+1] != ';':
            raise ValueError(f'{name}: ожидалась ; после заголовка')
        body = s[i+1:]
        if not pp and raw_ports:
            declarations = []
            for decl in re.finditer(r'\b(?:input|output|inout)\b[^;]+;', body):
                declarations.extend(ports(decl[0][:-1]))
            by_name = {p['name']: p for p in declarations}
            pp = [by_name[p] for p in split(raw_ports) if p in by_name]
        # Параметры, объявленные в теле старого Verilog.
        for decl in re.finditer(r'\bparameter\b([^;]+);', body):
            for p in parameters(decl[1]):
                if p['name'] not in {q['name'] for q in params}:
                    params.append(p)
        yield {'name': name, 'file': file, 'parameters': params,
               'ports': pp, 'instances': instances(body)}


def label(p):
    # Двунаправленный порт обозначаем явно, не полагаясь на цвет.
    return (p['name'] + (' ' + p['width'] if p['width'] else '')
            + (' (I/O)' if p['direction'] == 'inout' else ''))


def layout(m):
    """Один и тот же порядок выводов во всех форматах."""
    left = [p for p in m['ports'] if p['direction'] == 'input']
    right = [p for p in m['ports'] if p['direction'] != 'input']
    # Для длинных имён/разрядностей расширяем блок, а не уменьшаем шрифт.
    l = max([len(label(p)) for p in left] + [5])
    r = max([len(label(p)) for p in right] + [6])
    # Отдельные колонки для портов и центрального описания.
    side_w = max(90, max(l, r)*9+32)
    center_w = max(CENTER_MIN, len(m['name'])*12+48-2*side_w)
    w = 2*side_w+center_w
    w = ((w+19)//20)*20
    h = max(166, FIRST + ROW*(max(len(left), len(right), 1)-1) + PAD)
    return left, right, w, h


def columns(m):
    """Ширины подписей и центрального поля, одинаковые для всех форматов."""
    left, right, w, h = layout(m)
    center_w = min(w-180, CENTER_MIN)
    side_w = (w-center_w)//2
    return left, right, w, h, side_w, w-2*side_w


def make_dot(m):
    """DOT остаётся доступен, но SVG больше не зависит от раскладки Graphviz."""
    left, right, w, _, side_w, center_w = columns(m)
    esc = html.escape
    count = max(len(left), len(right), 1)
    rows = [f'<TR><TD COLSPAN="3" HEIGHT="40" ALIGN="CENTER"><FONT POINT-SIZE="18"><B>{esc(m["name"])}</B></FONT></TD></TR>',
            f'<TR><TD WIDTH="{side_w}" ALIGN="LEFT"><B>INPUT</B></TD>'
            f'<TD WIDTH="{center_w}">&#160;</TD><TD WIDTH="{side_w}" ALIGN="RIGHT"><B>OUTPUT</B></TD></TR>']
    for i in range(count):
        a = f'&#9679; {esc(label(left[i]))}' if i < len(left) else '&#160;'
        b = f'{esc(label(right[i]))} &#9679;' if i < len(right) else '&#160;'
        mid = (f'<TD ROWSPAN="{count}" ALIGN="CENTER" VALIGN="MIDDLE">'
               + '<BR/>'.join(esc(line) for line in DESCRIPTION.splitlines()) + '</TD>') if i == 0 else ''
        rows.append(f'<TR><TD PORT="in{i}" ALIGN="LEFT" HEIGHT="{ROW}">{a}</TD>'
                    f'{mid}<TD PORT="out{i}" ALIGN="RIGHT">{b}</TD></TR>')
    return ('digraph module_scheme {\n  rankdir=LR;\n'
            '  graph [bgcolor="white", pad="0.15"];\n'
            f'  node [shape=plain, fontname="{FONT}", fontsize=14, fontcolor="black"];\n'
            f'  core [tooltip={json.dumps(m["file"])}, label=<\n'
            f'    <TABLE BORDER="1" CELLBORDER="0" CELLSPACING="0" CELLPADDING="7" '
            f'COLOR="black" BGCOLOR="white" WIDTH="{w}">\n    '
            + '\n    '.join(rows) + '\n    </TABLE>\n  >];\n}\n')


def write_svg(path, m):
    """Рисуем SVG непосредственно по геометрии draw.io: без автолейаута."""
    left, right, w, h, _, _ = columns(m)
    margin = 12
    svg = ET.Element('svg', {'xmlns': 'http://www.w3.org/2000/svg',
                             'width': str(w+2*margin), 'height': str(h+2*margin),
                             'viewBox': f'{-margin} {-margin} {w+2*margin} {h+2*margin}'})
    ET.SubElement(svg, 'title').text = m['name']
    ET.SubElement(svg, 'desc').text = m['file']
    ET.SubElement(svg, 'rect', {'x': str(-margin), 'y': str(-margin),
                                 'width': str(w+2*margin), 'height': str(h+2*margin),
                                 'fill': '#FFFFFF'})
    ET.SubElement(svg, 'rect', {'x': '0', 'y': '0', 'width': str(w),
                                 'height': str(h), 'fill': '#FFFFFF',
                                 'stroke': '#000000', 'stroke-width': '1.5'})
    group = ET.SubElement(svg, 'g', {'font-family': 'Arial, Helvetica, sans-serif',
                                      'fill': '#000000'})
    def txt(value, x, y, size, anchor='middle', bold=False):
        attrs = {'x': str(x), 'y': str(y), 'font-size': str(size),
                 'text-anchor': anchor}
        if bold:
            attrs['font-weight'] = 'bold'
        ET.SubElement(group, 'text', attrs).text = value

    txt(m['name'], w/2, 30, 18, bold=True)
    txt('INPUT', 16, 59, 12, 'start', True)
    txt('OUTPUT', w-16, 59, 12, 'end', True)
    mid = (FIRST+h-PAD)/2
    for i, line in enumerate(DESCRIPTION.splitlines()):
        txt(line, w/2, mid-4+i*20, 14)
    for side, pp in ((0, left), (1, right)):
        for i, port in enumerate(pp):
            yy = FIRST+i*ROW
            ET.SubElement(group, 'circle', {'cx': str(side*w), 'cy': str(yy),
                                              'r': '4', 'fill': '#000000'})
            txt(label(port), 16 if side == 0 else w-16, yy+5,
                14, 'start' if side == 0 else 'end')
    ET.indent(svg, space='  ')
    ET.ElementTree(svg).write(path, encoding='utf-8', xml_declaration=True)


def new_drawio(name):
    """Обычный несжатый формат mxGraph, открываемый diagrams.net."""
    mx = ET.Element('mxfile', {'host': 'app.diagrams.net'})
    diagram = ET.SubElement(mx, 'diagram', {'id': 'rtl', 'name': name})
    model = ET.SubElement(diagram, 'mxGraphModel', {
        'grid': '1', 'gridSize': '10', 'guides': '1', 'connect': '1',
        'arrows': '1', 'page': '0', 'background': '#FFFFFF'})
    root = ET.SubElement(model, 'root')
    ET.SubElement(root, 'mxCell', {'id': '0'})
    ET.SubElement(root, 'mxCell', {'id': '1', 'parent': '0'})
    return mx, root


def compress_stencil(shape):
    """Формат Graph.compress: URI-кодирование, raw DEFLATE, Base64."""
    xml = ET.tostring(shape, encoding='unicode')
    encoded = quote(xml, safe="~!*'()-._").encode('ascii')
    compressor = zlib.compressobj(level=9, wbits=-15)
    data = compressor.compress(encoded) + compressor.flush()
    return base64.b64encode(data).decode('ascii')


def make_stencil(m):
    """Нативная масштабируемая фигура draw.io, без дочерних mxCell."""
    left, right, w, h, _, _ = columns(m)
    shape = ET.Element('shape', {'name': m['name'], 'w': str(w), 'h': str(h),
                                 'aspect': 'variable', 'strokewidth': 'inherit'})
    connections = ET.SubElement(shape, 'connections')
    for side, pp in ((0, left), (1, right)):
        for i, port in enumerate(pp):
            ET.SubElement(connections, 'constraint', {
                'x': str(side), 'y': str(round((FIRST+i*ROW)/h, 8)),
                'perimeter': '0', 'name': port['name']})
    background = ET.SubElement(shape, 'background')
    ET.SubElement(background, 'rect', {'x': '0', 'y': '0', 'w': str(w), 'h': str(h)})
    fg = ET.SubElement(shape, 'foreground')
    ET.SubElement(fg, 'fillstroke')
    ET.SubElement(fg, 'fontfamily', {'family': FONT})
    ET.SubElement(fg, 'fontcolor', {'color': '#000000'})

    def txt(value, x, y, size, align='center', bold=False):
        ET.SubElement(fg, 'fontsize', {'size': str(size)})
        ET.SubElement(fg, 'fontstyle', {'style': '1' if bold else '0'})
        ET.SubElement(fg, 'text', {'str': value, 'x': str(x), 'y': str(y),
                                   'align': align, 'valign': 'middle'})

    txt(m['name'], w/2, 23, 18, bold=True)
    txt('INPUT', 16, 54, 12, 'left', True)
    txt('OUTPUT', w-16, 54, 12, 'right', True)
    ET.SubElement(fg, 'fillcolor', {'color': '#000000'})
    for side, pp in ((0, left), (1, right)):
        for i, port in enumerate(pp):
            yy = FIRST+i*ROW
            ET.SubElement(fg, 'ellipse', {'x': str(side*w-4), 'y': str(yy-4),
                                          'w': '8', 'h': '8'})
            ET.SubElement(fg, 'fill')
            txt(label(port), 16 if side == 0 else w-16, yy, 14,
                'left' if side == 0 else 'right')
    return shape


def add_symbol(root, m, uid, x=40, y=40):
    left, right, w, h, _, center_w = columns(m)
    points = [[side, round((FIRST+i*ROW)/h, 8), 0]
              for side, ports_ in ((0, left), (1, right))
              for i in range(len(ports_))]
    # Все линии, названия и точки являются частью единственной фигуры.
    # aspect=fixed сохраняет пропорции при обычном перетаскивании угла.
    # Центральная подпись — значение mxCell; редактируется двойным щелчком.
    style = ('shape=stencil(' + compress_stencil(make_stencil(m)) + ');'
             'aspect=fixed;whiteSpace=wrap;html=0;'
             'fillColor=#FFFFFF;strokeColor=#000000;strokeWidth=1.5;'
             f'fontFamily={FONT};fontColor=#000000;fontSize=14;'
             'align=center;verticalAlign=middle;overflow=hidden;editable=1;'
             f'labelWidth={center_w-16};'
             'points=' + json.dumps(points, separators=(',', ':')) + ';')
    obj = ET.SubElement(root, 'object', {
        'id': uid, 'label': DESCRIPTION, 'tooltip': m['name']+'\n'+m['file'],
        'module': m['name'], 'source': m['file'],
        'parameters': json.dumps(m['parameters'], ensure_ascii=False),
        'instances': json.dumps(m['instances'], ensure_ascii=False)})
    block = ET.SubElement(obj, 'mxCell', {'parent': '1', 'vertex': '1',
                                          'connectable': '1', 'style': style})
    ET.SubElement(block, 'mxGeometry', {'x': str(x), 'y': str(y),
                                       'width': str(w), 'height': str(h), 'as': 'geometry'})
    return w, h


def write_drawio(path, modules, catalog=False):
    mx, root = new_drawio('RTL symbols' if catalog else modules[0]['name'])
    x = y = 40
    row_h = 0
    for i, m in enumerate(modules):
        _, _, w, _ = layout(m)
        if catalog and x > 40 and x+w > 1450:
            x, y, row_h = 40, y+row_h+80, 0
        w, h = add_symbol(root, m, f'm{i}', x, y)
        x += w+80
        row_h = max(row_h, h)
    ET.indent(mx, space='  ')
    ET.ElementTree(mx).write(path, encoding='utf-8', xml_declaration=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parent,
                        help='Корень проекта, содержащий rtl/')
    parser.add_argument('--no-svg', action='store_true', help='Не генерировать SVG')
    args = parser.parse_args()
    root = args.root.resolve()
    rtl, scheme = root/'rtl', root/'scheme'
    if not rtl.is_dir():
        print(f'ERROR: каталог не найден: {rtl}')
        return 1
    generated, modules, seen = [], [], set()
    errors = 0
    for path in sorted(rtl.rglob('*.v')):
        try:
            for m in parse(path.read_text(encoding='utf-8-sig'), path.relative_to(root).as_posix()):
                base = scheme/path.parent.relative_to(rtl)/m['name']
                if base in seen:
                    raise ValueError(f'Повторяющийся путь модуля: {base}')
                seen.add(base)
                base.parent.mkdir(parents=True, exist_ok=True)
                jp, dp, sp, xp = [base.with_suffix(ext) for ext in
                                   ('.json', '.dot', '.svg', '.drawio')]
                jp.write_text(json.dumps(m, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
                dp.write_text(make_dot(m), encoding='utf-8')
                write_drawio(xp, [m])
                generated.extend((jp, dp, xp))
                modules.append(m)
                if not args.no_svg:
                    write_svg(sp, m)
                    generated.append(sp)
        except (ValueError, OSError) as exc:
            errors += 1
            print(f'ERROR: {path.relative_to(root)}: {exc}')
    if modules:
        # Не совпадает с путём отдельного RTL-модуля.
        catalog = scheme/'_rtl_symbols.drawio'
        while catalog in generated:
            catalog = catalog.with_name('_'+catalog.name)
        write_drawio(catalog, modules, catalog=True)
        generated.append(catalog)
    else:
        print('WARNING: модули не найдены.')
    print(f'\nМодулей: {len(modules)}. Сгенерировано файлов: {len(generated)}.')
    for path in generated:
        print('  '+path.relative_to(root).as_posix())
    return int(errors > 0)


if __name__ == '__main__':
    raise SystemExit(main())
