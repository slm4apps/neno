; word p phrb 0 rel32
; word s slot 1 disp
jmp G_make_stack_for_S
G_make_stack_for_trap: int3
G_make_stack_for_S:
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
cmp rax, 1
jne G_make_stack_for_trap
mov rdx, r12
lea rsi, [rcx+15]
and rsi, -16
add r12, rsi
add r12, 16
cmp r12, rbx
jbe G_make_stack_for_roomy
mov rax, rsp
shr rax, 32
jnz G_make_stack_for_trap
push rcx
push rdx
push rsi
push rdi
lea rsi, [r12+1048576]
shr rsi, 20
shl rsi, 20
mov eax, 276824336
cmp rsi, [rax]
ja G_make_stack_for_trap
mov rdi, rbx
mov rbx, rsi
sub rsi, rdi
mov edx, 3
mov eax, 10
syscall
test rax, rax
jnz G_make_stack_for_trap
pop rdi
pop rsi
pop rdx
pop rcx
G_make_stack_for_roomy:
lea rdi, [rdx+16]
mov r11, rsi
shr r11, 3
and r11, -16
lea rax, [rdi+r11]
lea rcx, [rax+r11]
lea rsi, [rdi+rsi]
lea rdi, [rdi+r11*4]
lea r11, [rax-88]
mov [rdx], r11
mov qword ptr [rdx+8], 0
mov [r11], rdx
mov [r11+8], rsi
mov qword ptr [r11+16], 1
mov qword ptr [r11+24], 0
mov [r11+32], rcx
mov qword ptr [r11+40], 0
mov [r11+48], rdi
mov qword ptr [r11+56], 0
mov [r11+64], r14
mov [r11+72], rax
lea rsi, [rip+G_make_stack_for_pad]
mov [r11+80], rsi
mov eax, 1
mov rcx, rdx
lea r11, [r14+973078529]
mov [r11], rax
mov [r11+8], rcx
jmp G_make_stack_for_end
G_make_stack_for_pad: mov rax, [rsp]
mov rbx, [rsp+8]
mov rbp, [rsp+16]
mov r8, [rsp+24]
mov r9, [rsp+32]
mov r10, [rsp+40]
mov r12, [rsp+48]
mov r13, [rsp+56]
mov r14, [rsp+64]
mov r15, [rsp+72]
add rsp, 88
push rax
mov rsi, r9
.byte 0xe8
.long 973078528
pop rax
mov rcx, [rax+8]
mov rsp, [rcx]
jmp qword ptr [rsp+80]
G_make_stack_for_end:
