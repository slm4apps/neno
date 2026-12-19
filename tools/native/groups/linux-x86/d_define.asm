; word z size -1 imm32
; word gb gbase -1 imm32
; word gn gcount -1 imm32
sub rsp, 64
mov [rsp], r14
mov [rsp+16], r12
mov [rsp+24], r9
mov [rsp+32], r8
mov [rsp+40], rbp
mov [rsp+48], r10
mov r14, rsi
mov edx, 973078528
add rdx, r14
mov rcx, rdx
sub rcx, r9
jbe G_d_define_d
shr rcx, 3
mov rdi, r9
xor eax, eax
rep stosq
G_d_define_d: mov r9, rdx
mov rbp, 1
xor r10d, r10d
mov esi, 973078529
mov edi, 973078530
mov r11, rdi
shl r11, 32
or r11, rsi
mov [rsp+56], r11
mov rdx, [rsp]
add rdx, rsi
lea r11, [r14+rsi]
add rdi, rdx
G_d_define_m: cmp rdx, rdi
jae G_d_define_e
movups xmm0, [rdx]
movups [r11], xmm0
add rdx, 16
add r11, 16
jmp G_d_define_m
G_d_define_e:
