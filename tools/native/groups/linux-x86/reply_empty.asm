; word p phr -1 rel32
; word rd rtd -1 disp
; word e endj -1 rel32
mov r11d, 33
mov rsi, r9
.byte 0xe8
.long 973078528
sub r15, 16
lea rax, [r14+973078529]
cmp qword ptr [rax+8], 0
je G_reply_empty_n
.byte 0xe9
.long 973078530
G_reply_empty_n:
