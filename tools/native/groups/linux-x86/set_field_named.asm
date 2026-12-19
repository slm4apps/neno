; word h0 slotq 0 dispq
; word p phr -1 rel32
; word rd rtd -1 disp
; word e endj -1 rel32
mov r11d, 128
mov rsi, r9
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9+16], rax
mov [r9+24], rcx
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9+0], rax
mov [r9+8], rcx
movups xmm0, [r14+973078528]
movups [r9+32], xmm0
add r9, 48
.byte 0xe8
.long 973078529
sub r9, 48
sub r15, 16
movups xmm0, [r15]
movups [r14+973078528], xmm0
lea rax, [r14+973078530]
cmp qword ptr [rax+8], 0
je G_set_field_named_n
.byte 0xe9
.long 973078531
G_set_field_named_n:
