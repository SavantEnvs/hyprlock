// libFuzzer harness for hyprlock's widget text mini-language, IWidget::formatString (every label
// `text`, input-field `placeholder_text` / `fail_text` / `check_text` from the config goes through
// it). Setup and the one rejected input class are in format_common.hpp.
#include "format_common.hpp"

#include <cstdint>

extern "C" int LLVMFuzzerInitialize(int*, char***) {
    fmtSetup();
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
    std::string in(reinterpret_cast<const char*>(data), size);
    if (fmtNeedsCompositor(in))
        return -1;
    auto r = IWidget::formatString(in);
    (void)r;
    return 0;
}
