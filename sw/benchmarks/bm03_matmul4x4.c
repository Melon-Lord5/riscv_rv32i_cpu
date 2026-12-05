#include <stdint.h>

#define SZ 4

static int32_t mul_rv32i(int32_t a, int32_t b) {
    int neg = 0;
    uint32_t ua, ub, res = 0;
    if (a < 0) { neg ^= 1; ua = (uint32_t)(-a); } else { ua = (uint32_t)a; }
    if (b < 0) { neg ^= 1; ub = (uint32_t)(-b); } else { ub = (uint32_t)b; }
    while (ub) {
        if (ub & 1u) res += ua;
        ua <<= 1;
        ub >>= 1;
    }
    return neg ? -(int32_t)res : (int32_t)res;
}

int main(void) {
    volatile int32_t A[SZ][SZ];
    volatile int32_t B[SZ][SZ];
    volatile int32_t C[SZ][SZ];

    for (int i = 0; i < SZ; i++) {
        for (int j = 0; j < SZ; j++) {
            A[i][j] = (i * 3 - j * 2 + 1);
            B[i][j] = (j * 5 + i - 2);
        }
    }

    for (int i = 0; i < SZ; i++) {
        for (int j = 0; j < SZ; j++) {
            int32_t sum = 0;
            for (int k = 0; k < SZ; k++) {
                sum += mul_rv32i(A[i][k], B[k][j]);
            }
            C[i][j] = sum;
        }
    }

    int32_t checksum = 0;
    for (int i = 0; i < SZ; i++) {
        for (int j = 0; j < SZ; j++) {
            checksum = ((checksum << 4) + checksum) ^ C[i][j];
        }
    }
    return checksum;
}
