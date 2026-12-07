// Disable LeakSanitizer for every ASan-instrumented binary (leaks are not the bug class fuzzed).
extern "C" int __lsan_is_turned_off() { return 1; }
