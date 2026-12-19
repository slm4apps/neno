; word s slot 0 disp
jmp G_make_stack_S
G_make_stack_trap: int3
G_make_stack_S:
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
cmp rax, 1
jne G_make_stack_trap
mov rdx, r12
add r12, 16
cmp r12, rbx
jbe G_make_stack_roomy
mov rax, rsp
shr rax, 32
jnz G_make_stack_trap
push rcx
push rdx
push rsi
push rdi
lea rsi, [r12+1048576]
shr rsi, 20
shl rsi, 20
mov eax, 276824336
cmp rsi, [rax]
ja G_make_stack_trap
mov rdi, rbx
mov rbx, rsi
sub rsi, rdi
mov edx, 3
mov eax, 10
syscall
test rax, rax
jnz G_make_stack_trap
pop rdi
pop rsi
pop rdx
pop rcx
G_make_stack_roomy:
mov qword ptr [rdx], 0
mov rcx, rdx
mov eax, 1
lea r11, [r14+973078528]
mov [r11], rax
mov [r11+8], rcx
