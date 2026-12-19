; word p text 0 rel32
; word h hnd -1 rel32
; word r rt -1 disp
jmp G_d_before_path_S
G_d_before_path_trap: int3
G_d_before_path_S:
mov rdx, r12
add r12, 48
cmp r12, rbx
jbe G_d_before_path_roomy
mov rax, rsp
shr rax, 32
jnz G_d_before_path_trap
push rcx
push rdx
push rsi
push rdi
lea rsi, [r12+1048576]
shr rsi, 20
shl rsi, 20
mov eax, 276824336
cmp rsi, [rax]
ja G_d_before_path_trap
mov rdi, rbx
mov rbx, rsi
sub rsi, rdi
mov edx, 3
mov eax, 10
syscall
test rax, rax
jnz G_d_before_path_trap
pop rdi
pop rsi
pop rdx
pop rcx
G_d_before_path_roomy:
mov qword ptr [rdx+8], 3
mov qword ptr [rdx+16], 0
mov qword ptr [rdx+24], 0
lea rsi, [rip+973078528]
mov [rdx+16], rsi
lea rsi, [rip+973078529]
mov [rdx+32], rsi
lea rax, [r14+973078530]
mov rdi, [rax+8]
test rdi, rdi
jz G_d_before_path_f
mov rsi, [rdi]
mov [rdx], rsi
mov [rdi], rdx
jmp G_d_before_path_g
G_d_before_path_f: mov [rdx], rdx
G_d_before_path_g: mov qword ptr [rax], 1
mov [rax+8], rdx
