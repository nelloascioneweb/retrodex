@ A GBA game with a 128 KB flash save, like FireRed and the games made from
@ it: after the first 60 frames it switches to the second half (bank 1) once,
@ then writes one byte of 0x5A per frame there for 300 frames. A save state
@ taken half way and loaded again must leave the first half untouched
@ (all 0xFF) and finish the 300 bytes in the second one.
  .syntax unified
  .arm
  .text
  .globl _start
_start:
  b start
  .space 0xAC - 4
  .ascii "BNKS"
  .ascii "01"
  .byte 0x96
  .space 0x1C0 - 0xB3
  .align 2
  .ascii "FLASH1M_V103"
start:
  ldr r0, =0x0E000000
  ldr r5, =0x0E005555
  ldr r6, =0x0E002AAA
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
  bne 3f
  mov r4, #0xAA         @ switch to bank 1, once
  strb r4, [r5]
  mov r4, #0x55
  strb r4, [r6]
  mov r4, #0xB0
  strb r4, [r5]
  mov r4, #1
  strb r4, [r0]
3:cmp r1, #300
  bge frame
  mov r4, #0xAA         @ program one byte
  strb r4, [r5]
  mov r4, #0x55
  strb r4, [r6]
  mov r4, #0xA0
  strb r4, [r5]
  strb r3, [r0, r1]
  b frame
  .ltorg
