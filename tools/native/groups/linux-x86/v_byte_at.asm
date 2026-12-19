; word s slot 0 disp
; word c cold -1 rel32
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
lea rdi, [r14+973078528]
mov rdx, [rdi]
mov rsi, [rdi+8]
cmp rdx, 2
jne G_v_byte_at_k
cmp rax, 1
jne G_v_byte_at_k
mov rdi, [rsi]
cmp rcx, rdi
jae G_v_byte_at_k
movzx ecx, byte ptr [rsi+rcx+8]
mov eax, 1
mov [r15], rax
mov [r15+8], rcx
add r15, 16
jmp G_v_byte_at_e
G_v_byte_at_k: mov [r9+0], rdx
mov [r9+8], rsi
mov [r9+16], rax
mov [r9+24], rcx
lea rdi, [rax+rdx*4]
mov qword ptr [r9+32], 1
mov [r9+40], rdi
mov rsi, r9
add r9, 48
.byte 0xe8
.long 973078529
sub r9, 48
G_v_byte_at_e:
