." Привет, как тебя зовут? " cr


variable name 63 allot
variable cnt

0 cnt !

begin 
    key dup 10 <>
while
    dup emit name cnt @ + !
    cnt @ 1 + cnt !
repeat
cr
10 name cnt @ + !

0 cnt !
begin 
    name cnt @ + @ dup 10 <>
while
    emit
    cnt @ 1 + cnt !
repeat



cr
halt