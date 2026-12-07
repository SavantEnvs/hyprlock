// Functional self-test for IWidget::formatString (built with normal flags, run by mayhem/test.sh):
// formats each line of the input file and prints `<formatted>|cmd=<0/1>|always=<0/1>|force=<0/1>|
// every=<ms>`, which test.sh diffs against a golden. "\n" in the output is printed as "\\n".
#include "format_common.hpp"

#include <fstream>
#include <iostream>

int main(int argc, char** argv) {
    if (argc != 2)
        return 2;
    fmtSetup();
    std::ifstream f(argv[1]);
    if (!f)
        return 2;
    std::string line;
    while (std::getline(f, line)) {
        if (fmtNeedsCompositor(line)) {
            std::cout << "(needs compositor)\n";
            continue;
        }
        auto        r   = IWidget::formatString(line);
        std::string out;
        for (char c : r.formatted)
            out += c == '\n' ? std::string("\\n") : std::string(1, c);
        std::cout << out << "|cmd=" << r.cmd << "|always=" << r.alwaysUpdate << "|force=" << r.allowForceUpdate << "|every=" << r.updateEveryMs << "\n";
    }
    return 0;
}
