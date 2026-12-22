# Program file writer

`progfile.neno` reads a linked program on its standard input and writes the finished program file (before signing)
on its standard output. It uses the `progfile` plugin.

## Input

All numbers are 4 bytes, lowest byte first.

1. A header of 5 numbers: the target (1 Linux x86-64, 2 Linux arm64, 3 macOS arm64), the length of the blob, the
   length of the group, the place of the main phrase inside the blob, and the number of jumps.
2. Each jump as 2 numbers: its place in the group and its kind (1 rel32, 2 adr, 3 pg21, 4 lo12, 5 b26).
3. The blob, then the group.

The group must hold the start of the landing pad. For Linux x86-64 that is the 9 bytes
`48 8b 04 24 48 8b 5c 24 08`.

## Output

For a good input it writes the file and ends with exit code 0. For target 1 the file is a 64 bit ELF program for
x86-64: it starts with the bytes `7f 45 4c 46 02 01 01 00`, then 8 bytes of 0, then `02 00` (an executable) and
`3e 00` (x86-64). A small good input is the header 1, 1, 9, 0, 0, a blob of one byte `c3` and the 9 pad bytes
as the group; for it the program ends with exit code 0 and its output starts with those 20 bytes.

For a bad input it writes nothing on its standard output, one line on its error output and ends with exit code 2.
The line holds `cut off` when the input is shorter than its header says (or has no whole header), and
`unknown target` when the target is not 1, 2 or 3.
