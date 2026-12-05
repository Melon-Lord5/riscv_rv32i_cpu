#include <stdint.h>

#define N 32

int main(void) {
    volatile int32_t arr[N];
    uint32_t seed = 0x12345678u;
    for (int i = 0; i < N; i++) {
        seed = (seed << 1) ^ ((seed & 0x80000000u) ? 0x04C11DB7u : 0u);
        arr[i] = (int32_t)(seed & 0x0000FFFFu) - 32768;
    }

    for (int i = 0; i < N - 1; i++) {
        int swapped = 0;
        for (int j = 0; j < N - 1 - i; j++) {
            int32_t a = arr[j];
            int32_t b = arr[j + 1];
            if (a > b) {
                arr[j] = b;
                arr[j + 1] = a;
                swapped = 1;
            }
        }
        if (!swapped) break;
    }

    int32_t acc = 0;
    for (int i = 0; i < N; i++) {
        if (i > 0 && arr[i - 1] > arr[i]) return -1;
        acc ^= (arr[i] + i);
    }
    return acc;
}
