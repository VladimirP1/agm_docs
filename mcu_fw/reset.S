.syntax unified
.cpu cortex-m3
.thumb

.section .text.Reset_Handler,"ax",%progbits
.global Reset_Handler
.type Reset_Handler, %function
.thumb_func
Reset_Handler:
    cpsid i
    ldr r0, =__stack_top__
    msr msp, r0
    movs r0, #0
    msr control, r0
    msr basepri, r0
    msr faultmask, r0
    isb
    bl startup
1:
    b 1b
.size Reset_Handler, .-Reset_Handler
.section .note.GNU-stack,"",%progbits
