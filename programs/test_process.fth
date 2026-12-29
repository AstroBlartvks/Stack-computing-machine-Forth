#include "../os/sched.fth"

variable status
variable checks

: check ( flag -- )
    1 checks @ + checks !
    0= if ." FAIL " checks @ . cr halt then
;

: heap_pa ( -- pa )
    process.current process.proc_pagetable constants.HEAP_BASE
    vm.translate_address check
;

12288 vm.init_image context.init process.init sched.init
process.userinit
process.userinit
process.proc_count @ 1 = check
process.initproc @ dup 0 <> check dup process.RUNNING swap process.set_state runq.rq.curr !
process.getpid 1 = check
process.getppid 0= check
0 process.wait -1 = check
process.pick_ready 0= check
70 process.sbrk constants.HEAP_BASE = check
1337 heap_pa !

1 process.current process.saved_buf constants.CTX_DSP + !
process.fork 2 = check
0 process.wait -2 = check
2 process.find dup 0 <> check dup process.RUNNING swap process.set_state runq.rq.curr !
process.getppid 1 = check
heap_pa @ 1337 = check
77 heap_pa !
S" /missing" 0 process.exec -1 = check
S" /init" 0 process.exec 0= check
42 process.do_exit
process.initproc @ dup process.RUNNING swap process.set_state runq.rq.curr !
heap_pa @ 1337 = check
status process.wait 2 = check
status @ 42 = check
2 process.find 0= check
process.proc_count @ 1 = check
-70 process.sbrk constants.HEAP_BASE 70 + = check
-1 process.sbrk -1 = check
variable buf
variable original
variable a
variable b
variable c
variable args 8 allot

: fake_run ( p -- )
    process.current dup if
        process.RUNNABLE swap process.set_state
    else drop then
    dup process.RUNNING swap process.set_state
    runq.rq.curr !
;

: make_task ( -- p )
    ' process.first_task S" demo" process.create
    dup 0 <> check
;

: user_arg ( -- str )
    process.current process.proc_pagetable process.ARG_BASE
    vm.translate_address check
    dup @ process.ARG_BASE - +
;

vm.count_free_pages original !
process.buffer_alloc dup buf ! 0 <> check
vm.count_free_pages original @ 9 - = check
buf @ 527 + @ 0= check
buf @ process.buffer_free
vm.count_free_pages original @ = check
process.proc_count @ original !
0 S" bad" process.create 0= check
process.proc_count @ original @ = check
make_task a !
make_task b !
make_task c !
a @ sched.enqueue_task
sched.nr_running 3 = check
sched.pick_next_task a @ = check
b @ sched.dequeue_task
a @ process.Proc.run_next @ c @ = check
c @ process.Proc.run_prev @ a @ = check
b @ sched.enqueue_task
a @ sched.requeue_task
sched.pick_next_task c @ = check
runq.rq.tail @ a @ = check
b @ process.Proc.pid @ process.kill 0= check
b @ process.is_killed check
1 process.kill -1 = check
c @ process.discard
b @ process.discard
a @ process.discard
sched.nr_running 0= check
process.pick_ready 0= check
process.proc_count @ 1 = check

make_task a !
a @ process.Proc.pid @ status 1 process.waitpid 0= check
a @ fake_run
make_task b !
13 process.do_exit
b @ process.Proc.parent @ process.initproc @ = check
b @ process.Proc.ppid @ 1 = check
process.initproc @ fake_run
a @ process.Proc.pid @ original !
original @ status 0 process.waitpid original @ = check
status @ 13 = check
b @ fake_run
' process.first_task S" /demo" process.register_program
S" hello" args !
0 args 1 + !
S" /demo" args process.exec 0= check
user_arg S" hello" process.same_string check
process.current process.proc_pagetable original !
S" abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz0123456789" args !
S" /demo" args process.exec -1 = check
process.current process.proc_pagetable original @ = check
user_arg S" hello" process.same_string check
process.current process.saved_buf constants.CTX_DSP + 0 swap !
process.fork dup 0 > check original !
process.current process.saved_buf constants.CTX_TOS + @ original @ = check
original @ process.find fake_run
process.current process.saved_buf constants.CTX_TOS + @ 0= check
user_arg S" hello" process.same_string check
7 process.do_exit
b @ fake_run
status process.wait original @ = check
status @ 7 = check
9 process.do_exit
process.initproc @ fake_run
status process.wait 0 > check
status @ 9 = check
process.proc_count @ 1 = check
process.proc_head @ process.proc_tail @ = check
runq.rq.nr_running @ 0= check
0 runq.rq.curr !
process.RUNNABLE process.initproc @ process.set_state
make_task a !
make_task b !
make_task c !
sched.schedule
process.current process.initproc @ = check
context.current 1 = check
123 context.current constants.CTX_DSTACK context.write
sched.preempt_disable
sched.yield
context.current 1 = check
sched.need_resched check
sched.preempt_enable
sched.schedule
process.current a @ = check
sched.yield
process.current b @ = check
sched.yield
process.current c @ = check
process.initproc @ process.saved_buf dup 0 <> check
constants.CTX_DSTACK + @ 123 = check
sched.yield
process.current process.initproc @ = check
context.current constants.CTX_DSTACK context.read 123 = check
sched.nr_switches 5 = check
sched.nr_running 3 = check
2 sched.sleep_ticks
sched.schedule
sched.scheduler_tick
process.initproc @ process.get_state process.SLEEPING = check
sched.scheduler_tick
process.initproc @ process.get_state process.RUNNABLE = check
12 sched.sleep
sched.schedule
a @ process.get_state process.SLEEPING = check
12 sched.wakeup
a @ process.get_state process.RUNNABLE = check
process.procdump
." PASS " checks @ . cr halt
