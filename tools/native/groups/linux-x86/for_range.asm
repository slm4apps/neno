; word s slot 0 disp
; word h hid -1 disp
; word b blk -1 rel32
; word p phr -1 rel32
; word q phr -1 rel32
; loop G_for_range_top
jmp G_for_range_S
G_for_range_trap: int3
G_for_range_S:
mov rax, [r15-16]
mov rcx, [r15-8]
cmp rax, 1
je G_for_range_a
mov [r9+0], rax
mov [r9+8], rcx
mov rsi, r9
add r9, 16
.byte 0xe8
.long 973078531
sub r9, 16
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r15-16], rax
mov [r15-8], rcx
G_for_range_a: mov rax, [r15-32]
mov rcx, [r15-24]
cmp rax, 1
je G_for_range_g
mov [r9+0], rax
mov [r9+8], rcx
mov rsi, r9
add r9, 16
.byte 0xe8
.long 973078532
sub r9, 16
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r15-32], rax
mov [r15-24], rcx
G_for_range_g: sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
cmp rax, 1
jne G_for_range_trap
cmp rdx, 1
jne G_for_range_trap
lea rdi, [r14+973078529]
dec rsi
mov [rdi], rsi
mov [rdi+16], rcx
G_for_range_top: lea rdi, [r14+973078529]
mov rsi, [rdi]
inc rsi
mov [rdi], rsi
cmp rsi, [rdi+16]
jle G_for_range_r
.byte 0xe9
.long 973078530
G_for_range_r: lea rdi, [r14+973078528]
mov qword ptr [rdi], 1
mov [rdi+8], rsi
