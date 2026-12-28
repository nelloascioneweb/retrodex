@ A GBA game to try the cheats on. Every frame it looks at these, and writes in
@ its save the ones that changed (after a save state is loaded mGBA waits for a
@ quarter of a second without writes before it puts the save in its place):
@   byte 0  the money, read from memory and then put back to 100 (0x64)
@   byte 1  the price, read from the game itself (0x11)
@   byte 2  what a function of the game answers (0x33): codes with a
@           "master code" hook themselves there
@   byte 3  a count, one every 32 frames: the game is alive
  .syntax unified
  .text
  .globl _start
  .arm
_start:
  b start
  .space 0xAC - 4
  .ascii "CHTS"
  .ascii "01"
  .byte 0x96
  .space 0x1C0 - 0xB3
  .align 2
  .ascii "SRAM_V113"
  .align 2
start:
  mov r8, #0x0E000000
  mov r9, #0x02000000
  mov r10, #0x04000000
  mov r11, #0
  mov r4, #0x64
  strh r4, [r9]
frame:
1:ldrh r4, [r10, #6]    @ the line being drawn
  cmp r4, #170
  bne 1b
2:ldrh r4, [r10, #6]
  cmp r4, #170
  beq 2b
  ldrh r4, [r9]
  ldrb r5, [r8]
  and r4, r4, #0xFF
  cmp r4, r5
  strbne r4, [r8]
  mov r4, #0x64
  strh r4, [r9]
  ldr r5, =price
  ldrh r4, [r5]
  ldrb r5, [r8, #1]
  cmp r4, r5
  strbne r4, [r8, #1]
  mov r0, #0
  ldr r5, =answer + 1
  mov lr, pc
  bx r5
  ldrb r5, [r8, #2]
  cmp r0, r5
  strbne r0, [r8, #2]
  add r11, r11, #1
  tst r11, #31
  lsreq r5, r11, #5
  strbeq r5, [r8, #3]
  b frame
  .ltorg

  .org 0x300
  .thumb
answer:                 @ 08000300: the instruction the hook takes the place of
  movs r0, #0x33
  bx lr
  .org 0x310
price:                  @ 08000310
  .hword 0x11
  .hword 0
