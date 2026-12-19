; word s slot 0 disp
; word c cold -1 rel32
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
cmp rax, 1
jne G_xor_bits_as_k
cmp rdx, 1
jne G_xor_bits_as_k
mov r11, rsi
xor r11, rcx
jmp G_xor_bits_as_st
G_xor_bits_as_k: mov [r9+0], rdx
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
sub r15, 16
mov rax, [r15]
mov r11, [r15+8]
G_xor_bits_as_st: lea rdx, [r14+973078528]
mov [rdx], rax
mov [rdx+8], r11
