jmp G_stop_with_S
G_stop_with_trap: int3
G_stop_with_S:
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
cmp rax, 2
jne G_stop_with_trap
mov rdx, [rcx]
lea rsi, [rcx+8]
mov edi, 2
mov eax, 1
syscall
mov edi, 1
mov eax, 231
syscall
