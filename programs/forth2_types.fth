#lang FORTH2
typedef cell PID
typedef byte Sector[64]

struct Header
    byte kind
    byte flags
    half length
    PID pid
    ptr<Header> next
endstruct

Header saved_header
static_string hello 'Привет'
static_string legacy "Forth"

: factorial {: cell n -- cell :}
    n 2 < if 1 exit then
    n n 1- factorial *
;

: test {: cell i -- cell cell cell cell cell :}
    local Header h
    local Sector buffer
    local ptr<Header> p
    saved_header p !
    p @ let addr
    42 as PID addr.pid !
    10 h.kind !
    7 h.flags !
    1000 h.length !
    255 i buffer[] !
    h.kind @ h.flags @ h.length @ i buffer[] @ addr.pid @ as cell
;

hello @ . cr
legacy @ . cr
3 test
5 factorial
halt
