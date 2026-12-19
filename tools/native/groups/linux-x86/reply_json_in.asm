; word t0 text 0 rel32
; word p phr -1 rel32
; word rd rtd -1 disp
; word e endj -1 rel32
mov r11d, 67
mov rsi, r9
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9+0], rax
mov [r9+8], rcx
mov eax, 2
lea rcx, [rip+973078528]
mov [r9+16], rax
mov [r9+24], rcx
add r9, 32
.byte 0xe8
.long 973078529
sub r9, 32
sub r15, 16
lea rax, [r14+973078530]
cmp qword ptr [rax+8], 0
je G_reply_json_in_n
.byte 0xe9
.long 973078531
G_reply_json_in_n:
