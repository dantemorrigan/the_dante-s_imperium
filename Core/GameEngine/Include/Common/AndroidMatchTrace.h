#pragma once

#if defined(__ANDROID__)
#include <cstdarg>
#include <cstdio>
#include <cstdlib>

inline void traceAndroidMatch(const char* format, ...)
{
    const char* path = std::getenv("IMPERIUM_MATCH_TRACE");
    if (!path) return;
    if (FILE* f = std::fopen(path, "a")) {
        va_list args;
        va_start(args, format);
        std::vfprintf(f, format, args);
        va_end(args);
        std::fputc('\n', f);
        std::fclose(f);
    }
}
#endif
