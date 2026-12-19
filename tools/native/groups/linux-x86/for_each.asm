; word s slot 0 disp
; word l slot 1 disp
; word h hid -1 disp
; word b blk -1 rel32
; word c cold -1 rel32
; word d cold2 -1 rel32
; loop G_for_each_top
lea rdx, [r14+973078529]
mov rax, [rdx]
mov rcx, [rdx+8]
cmp rax, 2
je G_for_each_k
.byte 0xe9
.long 973078531
G_for_each_k: lea rdx, [r14+973078530]
mov [rdx], rax
mov [rdx+8], rcx
mov qword ptr [rdx+16], 1
mov qword ptr [rdx+24], 0
G_for_each_top: lea rdx, [r14+973078530]
mov rax, [rdx]
mov rcx, [rdx+8]
mov rsi, [rdx+24]
mov rdx, [rdx+16]
mov [r9+0], rax
mov [r9+8], rcx
mov [r9+16], rdx
mov [r9+24], rsi
mov rsi, r9
add r9, 32
.byte 0xe8
.long 973078532
sub r9, 32
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
lea rdx, [r14+973078530]
mov [rdx+32], rax
mov [rdx+40], rcx
test rcx, rcx
jz G_for_each_e
mov rax, [rdx]
mov rcx, [rdx+8]
mov rsi, [rdx+24]
mov rdx, [rdx+16]
mov [r9+0], rax
mov [r9+8], rcx
mov [r9+16], rdx
mov [r9+24], rsi
mov rsi, r9
add r9, 32
.byte 0xe8
.long 973078533
sub r9, 32
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
lea rdx, [r14+973078528]
mov [rdx], rax
mov [rdx+8], rcx
lea rdx, [r14+973078530]
mov rax, [rdx+40]
mov [rdx+24], rax
jmp G_for_each_x
G_for_each_e: .byte 0xe9
.long 973078531
G_for_each_x:
