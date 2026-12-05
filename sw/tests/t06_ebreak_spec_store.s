# t06_ebreak_spec_store.s — Speculative EBREAK Squash, Dirty Unread Store Flush,
# and Post-EBREAK Speculative Store Suppression Test
    .text
main:
    li   s0, 0x00008000
    li   t0, 0xCAFE1234
    li   t1, 0xBAD0DEAD
    li   t2, 0x00000007
    li   a0, 42

    # 1. Taken branch jumping over a speculative EBREAK (ex_redirect must flush EBREAK!)
    beq  t2, t2, safe_zone
    ebreak
    sw   t1, 4(s0)
safe_zone:
    addi a0, a0, 58         # a0 = 100

    # 2. Dirty store NEVER re-read before EBREAK (post-flush 64KB RAM check verifies 0xCAFE1234)
    sw   t0, 0(s0)
    sw   t2, 4(s0)

    # 3. Real EBREAK immediately followed by a speculative store at PC+4!
    #    Core MUST squash sw t1, 0(s0) so 0x8000 stays 0xCAFE1234 in flushed RAM.
    ebreak
    sw   t1, 0(s0)
    sw   t1, 4(s0)
