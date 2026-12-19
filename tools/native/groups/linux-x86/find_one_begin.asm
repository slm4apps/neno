; word t0 text 0 rel32
; word t1 text 1 rel32
; word t2 text 2 rel32
; word p phr -1 rel32
mov r11d, 36
mov rsi, r9
mov eax, 2
lea rcx, [rip+973078528]
mov [r9+0], rax
mov [r9+8], rcx
lea rcx, [rip+973078529]
mov [r9+16], rax
mov [r9+24], rcx
lea rcx, [rip+973078530]
mov [r9+32], rax
mov [r9+40], rcx
add r9, 48
.byte 0xe8
.long 973078531
sub r9, 48
sub r15, 16
