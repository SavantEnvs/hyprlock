// libFuzzer harness for hyprlock's config file (`hyprlock -c <file>`): the input is written to a
// config file in a private, otherwise empty scratch directory and loaded through CConfigManager +
// init() as main() does, then every widget's values are read as the renderer reads them. This
// reaches libhyprlang's parser and hyprlock's own handlers (source, bezier, animation, layout
// values, gradients, colours). Exceptions main() catches (std::exception) are not findings.
//
// State: g_pConfigManager / g_pAnimationManager are rebuilt for every input and reset after it;
// the scratch file is rewritten each time, so each result depends only on that input.
#include "config_common.hpp"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <unistd.h>

static std::string g_dir, g_path;

extern "C" int LLVMFuzzerInitialize(int*, char***) {
    // absolutePath() expands `~` with getenv("HOME"); give it one so `~` is not a harness-only null.
    setenv("HOME", "/tmp", 0);
    const char* tmp = getenv("TMPDIR");
    std::string tmpl = std::string(tmp && *tmp ? tmp : "/tmp") + "/hyprlock-fuzz-XXXXXX";
    if (!mkdtemp(tmpl.data()))
        abort();
    g_dir  = tmpl;
    g_path = g_dir + "/hyprlock.conf";
    Log::logger->setQuiet();
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
    FILE* f = fopen(g_path.c_str(), "wb");
    if (!f)
        abort();
    if (size)
        fwrite(data, 1, size, f);
    fclose(f);

    std::vector<CConfigManager::SWidgetConfig> widgets;
    if (hlLoadConfig(g_path.c_str(), &widgets, nullptr)) {
        size_t n = 0;
        for (auto& w : widgets)
            for (auto& [k, v] : w.values)
                n += hlFormatValue(v).size();
        (void)n;
    }
    hlReset();
    return 0;
}
