; word a slot 0 disp
; word b slot 1 disp
jmp G_v_dot_sum_S
G_v_dot_sum_trap: int3
G_v_dot_sum_S:
push r8
push r9
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
sub r15, 16
mov rdi, [r15]
mov r8, [r15+8]
cmp rax, 1
jne G_v_dot_sum_trap
cmp rdx, 1
jne G_v_dot_sum_trap
cmp rdi, 1
jne G_v_dot_sum_trap
lea r11, [r14+973078528]
mov r9, [r11]
mov r11, [r11+8]
cmp r9, 2
jne G_v_dot_sum_trap
lea rdi, [r14+973078529]
mov rax, [rdi]
mov rdi, [rdi+8]
cmp rax, 2
jne G_v_dot_sum_trap
mov rax, [r11]
sub rax, rsi
jb G_v_dot_sum_trap
shr rax, 1
cmp r8, rax
ja G_v_dot_sum_trap
mov rax, [rdi]
sub rax, rcx
jb G_v_dot_sum_trap
shr rax, 2
cmp r8, rax
ja G_v_dot_sum_trap
lea r11, [r11+rsi+8]
lea rdi, [rdi+rcx+8]
xor ecx, ecx
test r8, r8
jz G_v_dot_sum_d
G_v_dot_sum_l: movzx edx, byte ptr [r11]
movzx esi, byte ptr [r11+1]
shl rsi, 8
or rdx, rsi
shl rdx, 48
sar rdx, 48
mov esi, [rdi]
shl rsi, 32
sar rsi, 32
imul rdx, rsi
add rcx, rdx
add r11, 2
add rdi, 4
dec r8
jnz G_v_dot_sum_l
G_v_dot_sum_d: pop r9
pop r8
mov eax, 1
mov [r15], rax
mov [r15+8], rcx
add r15, 16
