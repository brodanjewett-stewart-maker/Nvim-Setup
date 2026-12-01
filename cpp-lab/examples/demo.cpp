// demo.cpp — a small playground for cpp-lab.
// Open it in nvim, press <space>Cd, then step with F10 / F11 (lines) or F6 / F7 (instructions).
#include <array>
#include <cstdio>

int square(int x) {
    return x * x;          // try <space>Cs with -O0 vs -O2 and watch this change
}

int sum_of_squares(const std::array<int, 5>& v) {
    int total = 0;
    for (int n : v) {
        total += square(n); // F11 here steps into square(); F7 steps one instruction
    }
    return total;
}

int main() {
    std::array<int, 5> values{1, 2, 3, 4, 5};
    int result = sum_of_squares(values);
    std::printf("sum of squares = %d\n", result);
    return 0;
}
