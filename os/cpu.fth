struct Cpu
    cell id

    cell curr
    cell scheduler_ctx
    cell runqueue

    cell preempt_count
    cell irq_depth

    cell ticks
    cell online
endstruct

: cpuid ( -- id )
;

: mycpu ( -- cpu )
;

: myproc ( -- proc )
;

