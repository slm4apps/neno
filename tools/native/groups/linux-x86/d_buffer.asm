; word n numd 0 rel32
; word s slot 1 disp
jmp G_d_buffer_S
G_d_buffer_trap: int3
G_d_buffer_S:
mov rcx, [rip+973078528]
mov rax, rcx
shr rax, 47
jnz G_d_buffer_trap
mov rdx, r12
lea rsi, [rcx+23]
and rsi, -16
add r12, rsi
cmp r12, rbx
jbe G_d_buffer_roomy
mov rax, rsp
shr rax, 32
jnz G_d_buffer_trap
push rcx
push rdx
push rsi
push rdi
lea rsi, [r12+1048576]
shr rsi, 20
shl rsi, 20
mov eax, 276824336
cmp rsi, [rax]
ja G_d_buffer_trap
mov rdi, rbx
mov rbx, rsi
sub rsi, rdi
mov edx, 3
mov eax, 10
syscall
test rax, rax
jnz G_d_buffer_trap
pop rdi
pop rsi
pop rdx
pop rcx
G_d_buffer_roomy:
mov [rdx], rcx
mov eax, 2
lea r11, [r14+973078529]
mov [r11], rax
mov [r11+8], rdx
