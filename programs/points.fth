#lang FORTH2

struct Point
    cell x
    cell y
endstruct

Point saved_point

: make_ram {: cell x cell y -- ptr<Point> :}
    x saved_point.x !
    y saved_point.y !
    saved_point
;

: init_point {: cell x cell y stackptr<Point> dst -- stackptr<Point> :}
    x dst.x !
    y dst.y !
    dst
;

: example {: -- cell cell :}
    10 20 make_ram let a
    local Point storage
    30 40 storage init_point let b

    a.x @ a.y @ +
    b.x @ b.y @ +
;

example
halt
