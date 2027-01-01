#lang FORTH2

#ignore stack_associate

: pair {: cell n -- cell :}
    n n 1+
;

: sum_pairs {: -- cell :}
    10 pair 20 pair + + +
;

sum_pairs
halt
