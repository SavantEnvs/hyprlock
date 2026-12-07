// Shared by the config fuzz harness and the config self-test: load one hyprlock config file
// exactly as main() does (`hyprlock -c <file>`), then read every widget's values the way the
// renderer does.
#pragma once
#include "src/config/ConfigManager.hpp"
#include "src/config/ConfigDataValues.hpp"
#include "src/core/AnimationManager.hpp"

#include <any>
#include <format>
#include <string>
#include <vector>

// Formats one widget value: Hyprlang INT/FLOAT/STRING, or a hyprlock custom value (layout,
// gradient) through its own toString().
inline std::string hlFormatValue(const std::any& v) {
    if (v.type() == typeid(Hyprlang::INT))
        return std::format("int {}", std::any_cast<Hyprlang::INT>(v));
    if (v.type() == typeid(Hyprlang::FLOAT))
        return std::format("float {}", std::any_cast<Hyprlang::FLOAT>(v));
    if (v.type() == typeid(Hyprlang::STRING)) {
        const auto S = std::any_cast<Hyprlang::STRING>(v);
        return std::format("str {}", S ? S : "(null)");
    }
    if (v.type() == typeid(void*)) {
        auto* P = (ICustomConfigValueData*)std::any_cast<void*>(v);
        return P ? std::format("custom {}", P->toString()) : "custom (null)";
    }
    return "unknown";
}

// Loads `path`. Returns false (and sets `err`) when the config is rejected with an exception,
// which main() catches and reports as "Config threw".
inline bool hlLoadConfig(const char* path, std::vector<CConfigManager::SWidgetConfig>* widgets, std::string* err) {
    g_pAnimationManager = makeUnique<CHyprlockAnimationManager>();
    bool ok             = true;
    try {
        g_pConfigManager = makeUnique<CConfigManager>(path);
        g_pConfigManager->init();
        auto w = g_pConfigManager->getWidgetConfigs();
        if (widgets)
            *widgets = std::move(w);
    } catch (const std::exception& ex) {
        ok = false;
        if (err)
            *err = ex.what();
    }
    return ok;
}

inline void hlReset() {
    g_pConfigManager.reset();
    g_pAnimationManager.reset();
}
