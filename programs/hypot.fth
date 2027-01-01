#lang FORTH2

struct PseudoFloat
    \ Описание: Смешанная дробь r + x / y.
    \ Пример: local PseudoFloat pf

    cell r
    \ Описание: Целая часть числа.
    \ Пример: pf.r @

    cell x
    \ Описание: Числитель дробной части.
    \ Пример: pf.x @

    cell y
    \ Описание: Знаменатель дробной части.
    \ Пример: pf.y @
endstruct

: PF_set {: cell r cell x cell y stackptr<PseudoFloat> dst -- :}
    \ Описание: Записывает и нормализует дробь при y > 0.
    \ Пример: 0 7 2 pf PF_set

    r x y / + dst.r !
    x y mod dst.x !
    y dst.y !
;

: PF_get {: stackptr<PseudoFloat> to cell from -- :}
    \ Описание: Преобразует целое число в PseudoFloat.
    \ Пример: pf 5 PF_get

    from to.r !
    0 to.x !
    1 to.y !
;

: PF_inv {: stackptr<PseudoFloat> a -- :}
    \ Описание: Изменяет знак числа.
    \ Пример: pf PF_inv

    0 a.r @ - a.r !
    0 a.x @ - a.x !
;

: PF_plus {:
    stackptr<PseudoFloat> a
    stackptr<PseudoFloat> b
    stackptr<PseudoFloat> res
    -- :}

\ Описание: Складывает два числа PseudoFloat.
\ Пример: a b res PF_plus

a.r @ b.r @ +

a.x @ b.y @ *
b.x @ a.y @ *
+

a.y @ b.y @ *

res PF_set
;

: PF_mul {:
    stackptr<PseudoFloat> a
    stackptr<PseudoFloat> b
    stackptr<PseudoFloat> res
    -- :}

\ Описание: Перемножает два числа PseudoFloat.
\ Пример: a b res PF_mul

a.r @ b.r @ *

a.r @ b.x @ * a.y @ *
b.r @ a.x @ * b.y @ *
+
a.x @ b.x @ *
+

a.y @ b.y @ *

res PF_set
;

struct Point
    \ Описание: Точка на двумерной плоскости.
    \ Пример: Point p1

    cell x
    \ Описание: Координата по оси X.
    \ Пример: p1.x @

    cell y
    \ Описание: Координата по оси Y.
    \ Пример: p1.y @
endstruct

struct Triangle
    \ Описание: Треугольник, заданный тремя вершинами.
    \ Пример: Triangle triangle

    ptr<Point> a
    \ Описание: Первая вершина.
    \ Пример: triangle.a @

    ptr<Point> b
    \ Описание: Вторая вершина.
    \ Пример: triangle.b @

    ptr<Point> c
    \ Описание: Третья вершина.
    \ Пример: triangle.c @
endstruct

: isqrt {: cell n -- cell :}
    \ Описание: Вычисляет целую часть квадратного корня.
    \ Пример: 36 isqrt .

    n 0= if
        0 exit
    then

    local cell lo
    local cell hi

    1 lo !
    n hi !

    begin lo @ hi @ <
    while
        hi @ lo @ - 1 + 1 >> lo @ + let mid

        mid n mid / <=
        if
            mid lo !
        else
            mid 1 - hi !
        then
    repeat

    lo @
;

: hypot {: ptr<Point> p1 ptr<Point> p2 -- cell :}
    \ Описание: Вычисляет целую часть расстояния между точками.
    \ Пример: p1 p2 hypot .

    p2.x @ p1.x @ - let dx
    p2.y @ p1.y @ - let dy

    dx dx *
    dy dy *
    +

    isqrt
;

: heron {: cell a cell b cell c -- cell :}
    \ Описание: Вычисляет целую часть площади по формуле Герона.
    \ Пример: 3 4 5 heron .

    a 0 <=
    b 0 <= or
    c 0 <= or
    if
        0 exit
    then

    a b + c <=
    a c + b <= or
    b c + a <= or
    if
        0 exit
    then

    local PseudoFloat pf

    0 a b + c + 2 pf PF_set

    local PseudoFloat ap
    local PseudoFloat bp
    local PseudoFloat cp

    ap a PF_get
    bp b PF_get
    cp c PF_get

    ap PF_inv
    bp PF_inv
    cp PF_inv

    local PseudoFloat resultpa
    local PseudoFloat resultpb
    local PseudoFloat resultpc

    pf ap resultpa PF_plus
    pf bp resultpb PF_plus
    pf cp resultpc PF_plus

    local PseudoFloat resultPA
    local PseudoFloat resultPAB
    local PseudoFloat resultPABC

    pf resultpa resultPA PF_mul
    resultPA resultpb resultPAB PF_mul
    resultPAB resultpc resultPABC PF_mul

    resultPABC.r @ isqrt
;

: find_S {: ptr<Triangle> tri -- cell :}
    \ Описание: Вычисляет площадь треугольника через формулу Герона.
    \ Пример: triangle find_S .

    tri.a @ let p1
    tri.b @ let p2
    tri.c @ let p3

    p1 p2 hypot let a
    p2 p3 hypot let b
    p3 p1 hypot let c

    a b c heron
;

: double_area {: ptr<Triangle> tri -- cell :}
    \ Описание: Вычисляет удвоенную площадь по координатам.
    \ Пример: triangle double_area .

    tri.a @ let a
    tri.b @ let b
    tri.c @ let c

    b.x @ a.x @ -
    c.y @ a.y @ -
    *

    b.y @ a.y @ -
    c.x @ a.x @ -
    *

    -

    dup 0 < if
        0 swap -
    then
;

: find_S_exact {: ptr<Triangle> tri -- cell :}
    \ Описание: Возвращает целую часть площади по координатам.
    \ Пример: triangle find_S_exact .

    tri double_area 1 >>
;

: print_S {: ptr<Triangle> tri -- :}
    \ Описание: Выводит площадь с точностью до половины единицы.
    \ Пример: triangle print_S cr

    tri double_area let twice

    twice 1 >> .

    twice 1 and if
        .b' .5'
    then
;

Point p1

0 p1.x !
0 p1.y !

Point p2

3 p2.x !
0 p2.y !

Point p3

0 p3.x !
4 p3.y !

Triangle triangle

p1 triangle.a !
p2 triangle.b !
p3 triangle.c !

.b' AB = '
p1 p2 hypot .
cr

.b' BC = '
p2 p3 hypot .
cr

.b' CA = '
p3 p1 hypot .
cr

.b' Heron = '
triangle find_S .
cr

.b' Area = '
triangle print_S
cr

halt
