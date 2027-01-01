#lang FORTH2

typedef cell PID
typedef cell FileDescriptor

struct Point
    cell x
    cell y
endstruct

struct ProcessInfo
    PID pid
    byte state
    cell priority
    ptr<ProcessInfo> next
endstruct

static_string welcome 'FORTH2 is running!'
static_string legacy_message "Old string"

: initialize {: stackptr<Point> p -- :}
    10 p.x !
    20 p.y !
;

: get_priority {: ptr<ProcessInfo> p -- cell :}
    p.priority @
;

: example ( -- )
    local Point p
    p initialize
    p.x @ p.y @ + let result
    local cell numbers[16]
    result 3 numbers[] !
    .b' Result: '
    3 numbers[] @ .
    cr
    .b' FORTH2 works!'
;

example
halt
