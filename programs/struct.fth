struct Object
    byte x
    byte y
    half z
    cell value
endstruct

Object obj

10 obj.x c!
20 obj.y c!
1337 obj.z w!
123456 obj.value cell!

obj.x c@ .
obj.y c@ .
obj.z w@ .
obj.value cell@ .

Object.size .

halt