; word s slot 0 disp
push r8
push r9
push r10
mov r11, r8
mov rax, [r11]
mov rdi, [r11+24]
cmp qword ptr [r11+16], 2
jne G_sys_end_as_a0
add rdi, 8
G_sys_end_as_a0:
mov rsi, [r11+40]
cmp qword ptr [r11+32], 2
jne G_sys_end_as_a1
add rsi, 8
G_sys_end_as_a1:
mov rdx, [r11+56]
cmp qword ptr [r11+48], 2
jne G_sys_end_as_a2
add rdx, 8
G_sys_end_as_a2:
mov r10, [r11+72]
cmp qword ptr [r11+64], 2
jne G_sys_end_as_a3
add r10, 8
G_sys_end_as_a3:
mov r8, [r11+88]
cmp qword ptr [r11+80], 2
jne G_sys_end_as_a4
add r8, 8
G_sys_end_as_a4:
mov r9, [r11+104]
cmp qword ptr [r11+96], 2
jne G_sys_end_as_a5
add r9, 8
G_sys_end_as_a5:
syscall
pop r10
pop r9
pop r8
mov r9, r8
mov rcx, rax
mov eax, 1
lea r11, [r14+973078528]
mov [r11], rax
mov [r11+8], rcx
