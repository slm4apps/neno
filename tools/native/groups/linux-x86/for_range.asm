; word s slot 0 disp
; word h hid -1 disp
; word b blk -1 rel32
; loop G_for_range_top
jmp G_for_range_S
G_for_range_trap: int3
G_for_range_S:
sub r15, 16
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
