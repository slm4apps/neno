; word p phrase 0 pg21
; word pl phlo 0 lo12
.inst 0x90000009 | ((262144 & 3) << 29) | ((262144 >> 2) << 5)
add x9, x9, #3329
mov x21, x20
str x9, [x20], #16
