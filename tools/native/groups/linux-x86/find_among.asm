; word s0 slotq 0 dispq
; word t1 text 1 rel32
; word t2 text 2 rel32
; word t3 text 3 rel32
; word h4 slotq 4 dispq
; word p phr -1 rel32
mov r11d, 83
mov rsi, r9
mov eax, 2
lea rcx, [rip+973078529]
mov [r9+0], rax
mov [r9+8], rcx
lea rcx, [rip+973078530]
mov [r9+16], rax
mov [r9+24], rcx
lea rcx, [rip+973078531]
mov [r9+32], rax
mov [r9+40], rcx
movups xmm0, [r14+973078532]
movups [r9+48], xmm0
add r9, 64
.byte 0xe8
.long 973078533
sub r9, 64
sub r15, 16
movups xmm0, [r15]
movups [r14+973078528], xmm0
