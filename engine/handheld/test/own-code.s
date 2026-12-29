@ A DS game of 64 MB with a game code that is in no list ("ZRXE"), as the hacks
@ that take one of their own. It writes 5A A5 at 0x40000 of its 512 KB flash,
@ once. Upper screen: green when the save of the time before is there, red when
@ not. Lower screen: green when what was just written can be read, red when not.
@ Built in .github/workflows/handheld.yml, which makes it 64 MB long.
	.syntax unified
	.arm
	.text
header:
	.ascii "RETRODEXSAVE"
	.ascii "ZRXE"
	.ascii "00"
	.byte 0, 0, 9			@ DS, no seed, 64 MB
	.org 0x20
	.word arm9 - header, 0x02000008, 0x02000000, arm9_end - arm9
	.word arm7 - header, 0x02380000, 0x02380000, arm7_end - arm7
	.org 0x80
	.word arm7_end - header, 0x4000

	.org 0x15c			@ the sum of the logo, which is left out
	.hword 0xcf56

	.org 0x8000			@ past the part of a cartridge that is encrypted
arm9:	.word 0xe7ffdeff, 0xe7ffdeff	@ the mark of a game that is not encrypted
	mov	r12, #0x04000000
	ldr	r0, =0x8203
	str	r0, [r12, #0x304]	@ both screens on
	mov	r0, #0x10000
	str	r0, [r12]		@ only the backdrop colour
	add	r1, r12, #0x1000
	str	r0, [r1]
	mov	r0, #0
	add	r1, r12, #0x200
	strh	r0, [r1, #4]		@ the cartridge is of this processor
	mov	r10, #0x05000000
	mov	r11, #0x001f		@ red
	strh	r11, [r10]
	add	r9, r10, #0x400
	strh	r11, [r9]
	mov	r8, #0x03e0		@ green
	add	r7, r12, #0x1a0

	bl	there
	strheq	r8, [r10]
	strheq	r8, [r9]
	beq	stop

	mov	r0, #0x06		@ writing allowed
	bl	last
	mov	r0, #0x0a		@ write a page
	bl	at
	mov	r0, #0x5a
	bl	spi
	mov	r0, #0xa5
	bl	last
	mov	r6, #0x10000
busy:	mov	r0, #0x05		@ until it is done, or for a while
	bl	spi
	bl	last
	tst	r0, #1
	beq	done
	subs	r6, r6, #1
	bne	busy
done:	bl	there
	strheq	r8, [r9]
stop:	b	stop

there:	mov	r5, lr			@ equal: the two bytes are there
	mov	r0, #0x03
	bl	at
	bl	spi
	mov	r4, r0
	bl	last
	orr	r0, r0, r4, lsl #8
	ldr	r1, =0x5aa5
	cmp	r0, r1
	bx	r5
at:	mov	r3, lr			@ the command, then the address 0x040000
	bl	spi
	mov	r0, #0x04
	bl	spi
	mov	r0, #0
	bl	spi
	mov	r0, #0
	bl	spi
	bx	r3
last:	mov	r1, #0xa000		@ one byte there and back, and the end of the command
	b	1f
spi:	ldr	r1, =0xa040
1:	strh	r1, [r7]
	strh	r0, [r7, #2]
2:	ldrh	r1, [r7]
	tst	r1, #0x80
	bne	2b
	ldrh	r0, [r7, #2]
	and	r0, r0, #0xff
	bx	lr
	.ltorg
arm9_end:

	.org 0x8800
arm7:	b	arm7
arm7_end:
