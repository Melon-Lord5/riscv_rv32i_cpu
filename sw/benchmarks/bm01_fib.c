#include <stdint.h>

static int32_t fib_rec(int32_t n) {
    if (n <= 1) return n;
    return fib_rec(n - 1) + fib_rec(n - 2);
}

int main(void) {
    volatile int32_t fib[20];
    fib[0] = 0;
    fib[1] = 1;
    for (int i = 2; i < 20; i++) {
        fib[i] = fib[i - 1] + fib[i - 2];
    }

    int32_t r12 = fib_rec(12); // 144
    int32_t sum = 0;
    for (int i = 0; i < 20; i++) {
        sum += fib[i];
    }
    // sum(fib[0..19]) = fib[21] - 1 = 10946 - 1 = 10945; + 144 = 11089
    return (fib[19] == 4181 && r12 == 144) ? (sum + r12) : -1;
}
