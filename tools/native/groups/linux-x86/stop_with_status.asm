jmp G_stop_with_status_S
G_stop_with_status_trap: int3
G_stop_with_status_S:
sub r15, 16
mov r8, [r15]
mov r10, [r15+8]
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
cmp rax, 2
jne G_stop_with_status_trap
mov rdx, [rcx]
lea rsi, [rcx+8]
mov edi, 2
mov eax, 1
syscall
mov edi, 1
cmp r8, 1
jne G_stop_with_status_e
lea rsi, [r10-1]
cmp rsi, 254
cmovbe rdi, r10
G_stop_with_status_e: mov eax, 231
syscall
