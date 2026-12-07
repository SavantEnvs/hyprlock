// Functional self-test for hyprlock's config loading (hyprlock ships no test suite): loads a config
// file the way main() does and prints a deterministic dump of the result: the error for a rejected
// config, else selected global values and every widget's values. test.sh diffs it against goldens.
#include "config_common.hpp"

#include <algorithm>
#include <cstdio>
#include <map>

int main(int argc, char** argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: %s <config>\n", argv[0]);
        return 2;
    }
    Log::logger->setQuiet();
    std::vector<CConfigManager::SWidgetConfig> widgets;
    std::string                                err;
    if (!hlLoadConfig(argv[1], &widgets, &err)) {
        printf("ERROR %s\n", err.c_str());
        hlReset();
        return 1;
    }
    for (const char* k : {"general:hide_cursor", "general:fail_timeout", "general:fractional_scaling", "animations:enabled", "auth:pam:enabled"}) {
        auto v = g_pConfigManager->getValue<Hyprlang::INT>(k);
        printf("global %s = %ld\n", k, (long)*v);
    }
    for (const char* b : {"linear", "myBezier", "broken", "default"})
        printf("bezier %s exists=%d\n", b, (int)g_pAnimationManager->bezierExists(b));
    printf("widgets %zu\n", widgets.size());
    for (auto& w : widgets) {
        printf("widget %s monitor=\"%s\"\n", w.type.c_str(), w.monitor.c_str());
        std::map<std::string, std::string> sorted;
        for (auto& [k, v] : w.values)
            sorted[k] = hlFormatValue(v);
        for (auto& [k, v] : sorted)
            printf("  %s: %s\n", k.c_str(), v.c_str());
    }
    hlReset();
    return 0;
}
