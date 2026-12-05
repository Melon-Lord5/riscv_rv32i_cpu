# t04_hazards_forwarding.s — Exhaustive Pipeline Hazard & Forwarding Stress Test
    .text
main:
    li   s0, 0x00008100
    li   t0, 10
    li   t1, 20

    # 1. Back-to-back EX->EX forwarding (distance 1)
    add  t2, t0, t1         # t2 = 30
    addi t3, t2, 5          # EX->EX rs1: t3 = 35
    sub  t4, t3, t2         # EX->EX rs1 (t3) + MEM->EX rs2 (t2): t4 = 5

    # 2. EX-over-MEM priority (both EX/MEM and MEM/WB write same rd = t5)
    li   t5, 100
    addi t5, t5, 50         # MEM/WB writes 150
    addi t5, t5, 25         # EX/MEM writes 175 -> next instr MUST pick 175!
    addi t6, t5, 1          # t6 = 176

    # 3. WB->ID internal regfile bypass (distance 3)
    li   a1, 7
    nop
    nop
    addi a2, a1, 3          # WB writes a1 in same cycle ID reads a1 -> a2 = 10

    # 4. Store test values to memory for Load-Use tests
    li   a3, 0x11223344
    sw   a3, 0(s0)
    li   a4, 0x00008104
    sw   a4, 4(s0)
    li   a5, 99
    sw   a5, 8(s0)

    # 5. Load-Use -> ALU (rs1)
    lw   s1, 0(s0)
    addi s2, s1, 1          # 1-cycle load-use stall

    # 6. Load-Use -> ALU (rs2)
    lw   s3, 8(s0)
    add  s4, a1, s3         # 1-cycle load-use stall on rs2

    # 7. Load-Use -> Store base address (rs1) and Store data (rs2)
    lw   s5, 4(s0)
    sw   s2, 12(s5)         # s5 is loaded address 0x8104 -> writes to 0x8110
    lw   s6, 0(s0)
    sw   s6, 16(s0)         # s6 is loaded store-data!

    # 8. Load-Use -> Conditional Branch
    lw   s7, 8(s0)
    bne  s7, a5, fail       # load-use into branch

    # 9. Load into x0 MUST NOT stall or forward bogus data
    lw   x0, 0(s0)
    addi s8, x0, 42

    # 10. JAL link register EX->EX forwarding
    jal  ra, fwd_link
    addi s9, ra, 0          # back-to-back read of ra written by JAL
    j    check

fwd_link:
    ret

fail:
    li   a0, 0xBAD00000
    ebreak

check:
    lw   t0, 12(s5)
    lw   t1, 16(s0)
    add  a0, t4, t6
    add  a0, a0, a2
    add  a0, a0, s2
    add  a0, a0, s4
    add  a0, a0, t0
    xor  a0, a0, t1
    add  a0, a0, s8
    xor  a0, a0, s9
    ebreak
