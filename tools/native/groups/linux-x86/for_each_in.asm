; word s slot 0 disp
; word h hid -1 disp
; word b blk -1 rel32
; loop G_for_each_in_top
jmp G_for_each_in_S
G_for_each_in_trap: int3
G_for_each_in_S:
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
test rax, rax
jz G_for_each_in_end
cmp rax, 2
jne G_for_each_in_trap
lea rdi, [r14+973078529]
mov [rdi], rcx
mov qword ptr [rdi+16], 0
G_for_each_in_top: lea rdi, [r14+973078529]
mov rcx, [rdi]
mov rsi, [rdi+16]
cmp rsi, [rcx]
jb G_for_each_in_r
G_for_each_in_end: .byte 0xe9
.long 973078530
G_for_each_in_r: movzx eax, byte ptr [rcx+rsi+8]
inc rsi
mov [rdi+16], rsi
lea rdx, [r14+973078528]
mov qword ptr [rdx], 1
mov [rdx+8], rax
