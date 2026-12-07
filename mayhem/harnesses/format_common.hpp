// Shared by the format-string fuzz harness and its self-test: set up what IWidget::formatString
// (the label / placeholder_text / fail_text mini-language: $USER, $DESC, $TIME, $TIME12, $ATTEMPTS,
// $ATTEMPTS[...], $FAIL, $PAMFAIL, $PAMPROMPT, $FPRINTFAIL, $FPRINTPROMPT, <br/>, cmd[update:...])
// needs, exactly as hyprlock has it at render time: a loaded CConfigManager and a real CAuth.
//
// The config is a fixed, empty one (all defaults: PAM on, fingerprint off) written once to a private
// scratch dir; CAuth's constructor only reads config values (PAM/fprintd are started later, by
// CAuth::start(), which is not called). Both live for the whole process: CAuth and CPam cache config
// value pointers in function-local statics, so they must not be rebuilt per input. formatString only
// reads them, so no input changes state another input sees.
#pragma once
#include "src/config/ConfigManager.hpp"
#include "src/core/AnimationManager.hpp"
#include "src/auth/Auth.hpp"
#include "src/renderer/widgets/IWidget.hpp"

#include <cstdio>
#include <cstdlib>
#include <string>

inline void fmtSetup() {
    setenv("HOME", "/tmp", 0);
    const char* tmp  = getenv("TMPDIR");
    std::string tmpl = std::string(tmp && *tmp ? tmp : "/tmp") + "/hyprlock-fmt-XXXXXX";
    if (!mkdtemp(tmpl.data()))
        abort();
    static const std::string path = tmpl + "/hyprlock.conf"; // CConfigManager keeps the pointer
    FILE*             f    = fopen(path.c_str(), "wb");
    if (!f)
        abort();
    fclose(f);
    Log::logger->setQuiet();
    g_pAnimationManager = makeUnique<CHyprlockAnimationManager>();
    g_pConfigManager    = makeUnique<CConfigManager>(path.c_str());
    g_pConfigManager->init();
    g_pAuth = makeUnique<CAuth>();
}

// `$LAYOUT` dereferences g_pHyprlock (m_uiActiveLayout) and g_pSeatManager, which only exist once
// CHyprlock has connected to a Wayland compositor (its constructor aborts without one); hyprlock
// never calls formatString before that. formatString's output is the input with some of its own
// characters removed ($ATTEMPTS[x] -> x, which can splice text together) and fixed text inserted
// (user name, time, empty auth messages), so it can only reach the `$LAYOUT` branch when "$LAYOUT"
// is a subsequence of the input. Those inputs are outside what this process can provide.
inline bool fmtNeedsCompositor(const std::string& in) {
    static const std::string K = "$LAYOUT";
    size_t                   k = 0;
    for (char c : in)
        if (c == K[k] && ++k == K.size())
            return true;
    return false;
}
