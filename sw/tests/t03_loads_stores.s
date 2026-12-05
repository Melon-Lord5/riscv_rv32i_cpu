# t03_loads_stores.s — Byte, Halfword, Word Loads & Stores across all byte lanes + sign extension
    .text
main:
    li   s0, 0x00008000     # Data region base
    li   s1, 0              # Checksum

    # Initialize 2 words to known patterns
    li   t0, 0xAABBCCDD
    sw   t0, 0(s0)
    li   t1, 0x11223344
    sw   t1, 4(s0)

    # Read back LW
    lw   t2, 0(s0)
    xor  s1, s1, t2

    # LB (sign-extended) across lanes 0..3 of 0xAABBCCDD
    lb   t3, 0(s0)          # 0xDD -> 0xFFFFFFDD
    lb   t4, 1(s0)          # 0xCC -> 0xFFFFFFCC
    lb   t5, 2(s0)          # 0xBB -> 0xFFFFFFBB
    lb   t6, 3(s0)          # 0xAA -> 0xFFFFFFAA
    add  s1, s1, t3
    add  s1, s1, t4
    add  s1, s1, t5
    add  s1, s1, t6

    # LBU (zero-extended) across lanes 0..3
    lbu  t3, 0(s0)
    lbu  t4, 1(s0)
    lbu  t5, 2(s0)
    lbu  t6, 3(s0)
    xor  s1, s1, t3
    xor  s1, s1, t4
    xor  s1, s1, t5
    xor  s1, s1, t6

    # LH / LHU across halfwords 0 and 2
    lh   t3, 0(s0)          # 0xFFFFCCDD
    lh   t4, 2(s0)          # 0xFFFFAABB
    lhu  t5, 0(s0)          # 0x0000CCDD
    lhu  t6, 2(s0)          # 0x0000AABB
    add  s1, s1, t3
    add  s1, s1, t4
    xor  s1, s1, t5
    xor  s1, s1, t6

    # SB to all 4 byte offsets of word at 8(s0)
    sw   x0, 8(s0)
    li   t0, 0x81
    sb   t0, 8(s0)
    li   t0, 0x72
    sb   t0, 9(s0)
    li   t0, 0xF3
    sb   t0, 10(s0)
    li   t0, 0x04
    sb   t0, 11(s0)
    lw   t1, 8(s0)          # 0x04F37281
    add  s1, s1, t1

    # SH to both halfwords of word at 12(s0)
    li   t0, 0x8001
    sh   t0, 12(s0)
    li   t0, 0x7FFE
    sh   t0, 14(s0)
    lw   t1, 12(s0)         # 0x7FFE8001
    xor  s1, s1, t1

    # Positive & negative sign check via LB/LH
    lb   t2, 8(s0)          # 0xFFFFFF81
    lb   t3, 9(s0)          # 0x00000072
    lh   t4, 12(s0)         # 0xFFFF8001
    lh   t5, 14(s0)         # 0x00007FFE
    add  s1, s1, t2
    add  s1, s1, t3
    add  s1, s1, t4
    add  s1, s1, t5

    mv   a0, s1
    ebreak
