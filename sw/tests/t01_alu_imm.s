# t01_alu_imm.s — Complete RV32I ALU, Immediate, Shift, LUI, AUIPC, and x0 Immutability Test
    .text
main:
    # 1. Verify x0 is strictly immutable across ALU/LUI/AUIPC
    addi x0, x0, 123
    lui  x0, 0xABCDE
    auipc x0, 0x1
    add  x1, x0, x0         # x1 = 0

    # 2. LUI and AUIPC
    lui  x2, 0x12345        # x2 = 0x12345000
    auipc x3, 0x00001       # x3 = PC + 0x1000
    addi x4, x0, -1         # x4 = 0xFFFFFFFF
    addi x5, x0, 2047       # x5 = 0x000007FF
    addi x6, x0, -2048      # x6 = 0xFFFFF800

    # 3. Logical immediates (sign-extended 12-bit imm)
    xori x7, x5, -1         # ~0x7FF = 0xFFFFF800
    ori  x8, x0, 0x555
    andi x9, x8, 0x3F0      # 0x555 & 0x3F0 = 0x150

    # 4. Comparison immediates (SLTI / SLTIU)
    slti  x10, x4, 0        # -1 < 0 signed -> 1
    sltiu x11, x4, 1        # 0xFFFFFFFF < 1 unsigned -> 0
    sltiu x12, x5, -1       # 0x7FF < 0xFFFFFFFF unsigned -> 1
    slti  x13, x5, -1       # 2047 < -1 signed -> 0

    # 5. Shift immediates (SLLI, SRLI, SRAI)
    lui  x14, 0x80001
    slli x15, x14, 4        # 0x00010000
    srli x16, x14, 4        # 0x08000100
    srai x17, x14, 4        # 0xF8000100

    # 6. Register-Register ALU (ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND)
    li   x18, 0x80000010
    li   x19, 4
    add  x20, x18, x19
    sub  x21, x18, x19
    sll  x22, x18, x19
    srl  x23, x18, x19
    sra  x24, x18, x19
    slt  x25, x18, x19      # signed: neg < pos -> 1
    sltu x26, x18, x19      # unsigned: 0x80000010 < 4 -> 0
    xor  x27, x20, x21
    or   x28, x22, x23
    and  x29, x24, x20

    # 7. Shift amount masking (only lower 5 bits of rs2 used)
    li   x30, 0x12345678
    li   x31, 0xFFFFFFE4    # rs2[4:0] = 4
    sll  x20, x30, x31
    srl  x21, x30, x31
    sra  x22, x30, x31

    # Fold checksum into a0 (x10)
    add  x10, x10, x2
    add  x10, x10, x3
    xor  x10, x10, x17
    add  x10, x10, x20
    xor  x10, x10, x21
    add  x10, x10, x22
    add  x10, x10, x25
    add  x10, x10, x26
    add  x10, x10, x29
    ebreak
