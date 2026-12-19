; word s slot 0 disp
jmp G_make_buffer_S
G_make_buffer_trap: int3
G_make_buffer_S:
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
cmp rax, 1
jne G_make_buffer_trap
mov rax, rcx
shr rax, 47
jnz G_make_buffer_trap
mov rdx, r12
lea rsi, [rcx+23]
and rsi, -16
add r12, rsi
cmp r12, rbx
jbe G_make_buffer_roomy
mov rax, rsp
shr rax, 32
jnz G_make_buffer_trap
push rcx
push rdx
push rsi
push rdi
lea rsi, [r12+1048576]
shr rsi, 20
shl rsi, 20
mov eax, 276824336
cmp rsi, [rax]
ja G_make_buffer_trap
mov rdi, rbx
mov rbx, rsi
sub rsi, rdi
mov edx, 3
mov eax, 10
syscall
test rax, rax
jnz G_make_buffer_trap
pop rdi
pop rsi
pop rdx
pop rcx
G_make_buffer_roomy:
mov [rdx], rcx
mov rcx, rdx
mov eax, 2
lea r11, [r14+973078528]
mov [r11], rax
mov [r11+8], rcx
