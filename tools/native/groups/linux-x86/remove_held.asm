; word h0 slotq 0 dispq
; word p phr -1 rel32
; word rd rtd -1 disp
; word e endj -1 rel32
mov r11d, 44
mov rsi, r9
movups xmm0, [r14+973078528]
movups [r9+0], xmm0
add r9, 16
.byte 0xe8
.long 973078529
sub r9, 16
sub r15, 16
xorps xmm0, xmm0
movups [r14+973078528], xmm0
lea rax, [r14+973078530]
cmp qword ptr [rax+8], 0
je G_remove_held_n
.byte 0xe9
.long 973078531
G_remove_held_n:
