# t05_branch_cache_stress.s — Branch Predictor Training/Flipping, JALR Mispredict,
# Branch Mispredict + Cache Miss Overlap, and 3-Way Set-Conflict Dirty Eviction Stress
# D-Cache geometry: 4 KB, 2-way, 16B line => 128 sets => set stride = 2048 B (0x800).
    .text
main:
    li   s0, 0x00008000     # Set 0, Tag A
    li   s1, 0x00008800     # Set 0, Tag B (+2 KB)
    li   s2, 0x00009000     # Set 0, Tag C (+4 KB -> forces eviction of LRU!)
    li   s3, 0              # Checksum

    # 1. Loop to train 2-bit BHT to Strongly Taken (11), then exit mispredict
    li   t0, 12
    li   t1, 0
loop_train:
    addi t1, t1, 1
    addi t0, t0, -1
    bnez t0, loop_train
    add  s3, s3, t1

    # 2. Alternating taken/not-taken loop to test BHT hysteresis
    li   t0, 8
    li   t2, 0
alt_loop:
    andi t3, t0, 1
    beqz t3, alt_even
    addi t2, t2, 3
    j    alt_next
alt_even:
    addi t2, t2, 5
alt_next:
    addi t0, t0, -1
    bnez t0, alt_loop
    add  s3, s3, t2

    # 3. Indirect JALR target change (BTB predicts old target, EX catches target mismatch)
    la   t4, tgt_a
    jalr ra, t4, 0
    la   t4, tgt_b          # same JALR site? Test loop with changing function ptr
    li   t5, 4
    sw   t4, 0(s0)          # store tgt_b
    la   t6, tgt_a
    sw   t6, 4(s0)          # store tgt_a in same line
    li   t0, 0
jalr_loop:
    andi t1, t0, 1
    slli t1, t1, 2
    add  t2, s0, t1
    lw   t3, 0(t2)
    jalr ra, t3, 0          # BTB hits on PC of jalr, but target alternates A <-> B!
    addi t0, t0, 1
    li   t1, 4
    blt  t0, t1, jalr_loop

    # 4. 3-way Set 0 conflict dirty eviction + byte/halfword partial write-allocate
    li   t0, 0x11111111
    sw   t0, 0(s0)          # Allocate Set 0 Way A, dirty=1
    li   t1, 0x22222222
    sw   t1, 0(s1)          # Allocate Set 0 Way B, dirty=1
    li   t2, 0x33333333
    sw   t2, 0(s2)          # Miss on Set 0 -> MUST writeback Way A (LRU) to RAM!
    li   t3, 0x44
    sb   t3, 1(s0)          # Miss on s0 -> writes back Way B, refills s0 with 0x11111111 -> merges 0x44!
    li   t4, 0x5566
    sh   t4, 2(s1)          # Miss on s1 -> writes back s2, refills s1 with 0x22222222 -> merges 0x5566!

    # Read all 3 back to verify dirty writebacks persisted in backing RAM
    lw   a1, 0(s0)          # expect 0x11114411
    lw   a2, 0(s1)          # expect 0x55662222
    lw   a3, 0(s2)          # expect 0x33333333
    add  s3, s3, a1
    xor  s3, s3, a2
    add  s3, s3, a3

    # 5. Branch mispredict right after dirty eviction / cache miss
    lw   t5, 0(s2)
    li   t6, 0x33333333
    bne  t5, t6, misp_trap
    addi s3, s3, 77
    j    done
misp_trap:
    li   s3, 0xDEAD0001
    j    done

tgt_a:
    addi s3, s3, 11
    ret

tgt_b:
    addi s3, s3, 29
    ret

done:
    mv   a0, s3
    ebreak
