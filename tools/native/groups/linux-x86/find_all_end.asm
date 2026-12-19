; word s9 pslot -1 dispq
; word p phr -1 rel32
; word rd rtd -1 disp
; word e endj -1 rel32
mov r11d, 40
mov rsi, r9
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9+0], rax
mov [r9+8], rcx
add r9, 16
.byte 0xe8
.long 973078529
sub r9, 16
sub r15, 16
movups xmm0, [r15]
movups [r14+973078528], xmm0
lea rax, [r14+973078530]
cmp qword ptr [rax+8], 0
je G_find_all_end_n
.byte 0xe9
.long 973078531
G_find_all_end_n:
