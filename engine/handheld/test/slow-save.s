@ A GBA game that writes its save slowly, one byte of 0x5A per frame for 300
@ frames after the first 60, as the real ones do: to try leaving half way.
  .syntax unified
  .arm
  .text
  .globl _start
_start:
  b start
  .space 0xAC - 4
  .ascii "SLOW"
  .ascii "01"
  .byte 0x96
  .space 0x1C0 - 0xB3
  .align 2
  .ascii "SRAM_V113\0\0\0"
start:
  mov r0, #0x0E000000
  mov r2, #0x04000000
  mov r3, #0x5A
  mvn r1, #59           @ -60
frame:
1:ldrh r4, [r2, #6]     @ the line being drawn
  cmp r4, #160
  bne 1b
2:ldrh r4, [r2, #6]
  cmp r4, #160
  beq 2b
  add r1, r1, #1
  cmp r1, #0
  blt frame
  cmp r1, #300
  strblt r3, [r0, r1]
  b frame
