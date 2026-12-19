; word a slot 0 disp
; word b slot 1 disp
lea rax, [r14+973078528]
mov rax, [rax+8]
lea rcx, [r14+973078529]
mov rcx, [rcx+8]
mov [rcx+8], rax
sub rsp, 88
mov [rsp+8], rbx
mov [rsp+16], rbp
mov [rsp+24], r8
mov [rsp+32], r9
mov [rsp+40], r10
mov [rsp+48], r12
mov [rsp+56], r13
mov [rsp+64], r14
mov [rsp+72], r15
lea rdx, [rip+G_switch_stack_c]
mov [rsp+80], rdx
mov [rax], rsp
mov rsp, [rcx]
jmp qword ptr [rsp+80]
G_switch_stack_c: mov rbx, [rsp+8]
mov rbp, [rsp+16]
mov r8, [rsp+24]
mov r9, [rsp+32]
mov r10, [rsp+40]
mov r12, [rsp+48]
mov r13, [rsp+56]
mov r14, [rsp+64]
mov r15, [rsp+72]
add rsp, 88
