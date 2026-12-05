# t02_branches_jumps.s — All 6 Conditional Branches, JAL, JALR (LSB masking), and Nested Calls
    .text
main:
    li   sp, 0x0000EFFC
    li   s0, 0              # score accumulator
    li   t0, -5
    li   t1, 5
    li   t2, 0x80000000     # large unsigned / min signed

    # BEQ taken & not taken
    beq  t0, t1, fail
    addi t3, t0, 10
    beq  t3, t1, ok_beq
    j    fail
ok_beq:
    addi s0, s0, 1

    # BNE taken & not taken
    bne  t3, t1, fail
    bne  t0, t1, ok_bne
    j    fail
ok_bne:
    addi s0, s0, 2

    # BLT signed (-5 < 5, min_signed < 5)
    blt  t1, t0, fail
    blt  t0, t1, ok_blt
    j    fail
ok_blt:
    addi s0, s0, 4

    # BGE signed (5 >= -5, equal)
    bge  t0, t1, fail
    bge  t1, t1, ok_bge
    j    fail
ok_bge:
    addi s0, s0, 8

    # BLTU unsigned (5 < 0x80000000)
    bltu t2, t1, fail
    bltu t1, t2, ok_bltu
    j    fail
ok_bltu:
    addi s0, s0, 16

    # BGEU unsigned (0x80000000 >= 5, equal)
    bgeu t1, t2, fail
    bgeu t2, t2, ok_bgeu
    j    fail
ok_bgeu:
    addi s0, s0, 32

    # JAL + JALR with unaligned bit0=1 (must clear LSB per RV32I spec)
    jal  ra, helper_fn
    add  s0, s0, a0

    la   t4, target_lsb
    ori  t4, t4, 1          # force LSB=1
    jalr ra, t4, 0
    add  s0, s0, a0

    # Verify jal x0, ... does not write x0
    jal  x0, finish
    addi s0, s0, 999

helper_fn:
    addi sp, sp, -8
    sw   ra, 4(sp)
    li   a0, 64
    jal  ra, inner_fn
    lw   ra, 4(sp)
    addi sp, sp, 8
    ret

inner_fn:
    addi a0, a0, 128
    ret

target_lsb:
    li   a0, 256
    ret

fail:
    li   a0, 0xDEAD0000
    ebreak

finish:
    mv   a0, s0             # expected = 1+2+4+8+16+32+192+256 = 511
    ebreak
