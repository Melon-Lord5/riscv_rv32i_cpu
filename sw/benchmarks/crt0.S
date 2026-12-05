    .section .text.init
    .globl _start
_start:
    li   sp, 0x0000EFFC
    # Zero .bss if present
    la   t0, __bss_start
    la   t1, __bss_end
1:
    bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:
    call main
    # Return value from main remains in a0 (x10)
    ebreak
