// Optional, read-only presentation overlay for Imperium Zero Hour.
#pragma once
#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <map>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace ImperiumLanguagePack {

inline constexpr std::uint32_t maxArchiveBytes = 1024u * 1024u * 1024u;
inline constexpr std::uint32_t maxCsfBytes = 16u * 1024u * 1024u;
inline constexpr std::uint32_t maxDirectoryBytes = 8u * 1024u * 1024u;
inline constexpr std::uint32_t maxEntries = 20000;
inline constexpr std::uint32_t textBufferLength = 10u * 1024u;
inline constexpr std::string_view textPath = "data/english/generals.csf";
inline constexpr std::string_view moviePrefix = "data/english/movies/";
inline constexpr char archiveKey[] = ":imperium-language-overlay:";
inline constexpr char textLookupPath[] = "imperium-localization/russian.csf";
inline constexpr char movieLookupPrefix[] = "imperium-localization/movies/";

void setFilePath(const char* path);
bool isMounted();
#ifdef _WIN32
// An internal File::access bit (no ABI change); never forwarded to CRT flags.
inline constexpr int utf8ReadOnlyFilePath = 1 << 20;
#endif

struct Entry {
    std::uint32_t offset;
    std::uint32_t size;
};

struct Pack {
    std::map<std::string, Entry> files;
    const char* error = nullptr;
};

inline std::uint32_t little32(const unsigned char* p) {
    return p[0] | (std::uint32_t(p[1]) << 8) | (std::uint32_t(p[2]) << 16) | (std::uint32_t(p[3]) << 24);
}

inline std::uint32_t big32(const unsigned char* p) {
    return p[3] | (std::uint32_t(p[2]) << 8) | (std::uint32_t(p[1]) << 16) | (std::uint32_t(p[0]) << 24);
}

inline std::string approvedPath(std::string_view raw) {
    std::string path;
    path.reserve(raw.size());
    for (unsigned char c : raw) {
        if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
        if (c == '\\') c = '/';
        if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
              c == '/' || c == '_' || c == '-' || c == '.' || c == ' ')) return {};
        path.push_back(static_cast<char>(c));
    }
    if (path == textPath || path == "data/russian/generals.csf") return std::string(textPath);
    // GeneralsX @feature Gemini 09/12/2026 Allow optional localized Bink movies in the read-only language overlay.
    for (std::string_view prefix : {"data/english/movies/", "data/russian/movies/"}) {
        if (path.size() > prefix.size() && std::string_view(path).substr(0, prefix.size()) == prefix) {
            const std::string_view file = std::string_view(path).substr(prefix.size());
            const auto dot = file.find('.');
            if (file.find('/') == std::string_view::npos && dot != std::string_view::npos &&
                dot > 0 && file.substr(dot) == ".bik")
                return std::string(moviePrefix).append(file);
            return {};
        }
    }
    constexpr std::string_view audio = "data/audio/";
    std::string_view tail(path);
    if (tail.substr(0, audio.size()) != audio) return {};
    tail.remove_prefix(audio.size());
    const auto category = tail.substr(0, tail.find('/'));
    if (category != "sounds" && category != "speech") return {};
    if (tail.size() <= category.size()) return {};
    tail.remove_prefix(category.size() + 1);
    const auto language = tail.substr(0, tail.find('/'));
    if ((language != "english" && language != "russian") || tail.size() <= language.size()) return {};
    tail.remove_prefix(language.size() + 1);
    const auto dot = tail.find('.');
    if (tail.find('/') != std::string_view::npos || dot == std::string_view::npos ||
        dot == 0 || tail.substr(dot) != ".wav") return {};
    return std::string(audio).append(category).append("/english/").append(tail);
}

inline bool validCsf(const std::vector<unsigned char>& b) {
    // Match GameText.cpp's parser and fixed buffer bounds before it sees external text.
    if (b.size() < 24 || little32(b.data()) != 0x43534620) return false;
    const auto version = little32(b.data() + 4);
    const auto labels = little32(b.data() + 8);
    const auto expectedStrings = little32(b.data() + 12);
    const auto skip = little32(b.data() + 16);
    if (version < 1 || version > 3 || !labels || labels > 50000 ||
        expectedStrings > 100000 || skip > b.size() - 24) return false;
    std::size_t p = 24u + skip;
    std::uint32_t strings = 0;
    const auto word = [&](std::uint32_t& word) {
        if (b.size() - p < 4) return false;
        word = little32(b.data() + p);
        p += 4;
        return true;
    };
    const auto bytes = [&](std::uint32_t size) {
        if (size > b.size() - p) return false;
        p += size;
        return true;
    };
    for (std::uint32_t i = 0; i < labels; ++i) {
        std::uint32_t tag, count, size;
        if (!word(tag) || tag != 0x4c424c20 || !word(count) || count > expectedStrings - strings ||
            !word(size) || !size || size >= textBufferLength || !bytes(size)) return false;
        strings += count;
        while (count--) {
            if (!word(tag) || (tag != 0x53545220 && tag != 0x53545257) ||
                !word(size) || size >= textBufferLength * 2 || !bytes(size * 2)) return false;
            if (tag == 0x53545257 && (!word(size) || size >= textBufferLength || !bytes(size))) return false;
        }
    }
    return p == b.size() && strings == expectedStrings;
}

template <class Read>
Pack readPack(std::uint32_t size, Read read) {
    const auto bad = [](const char* description) { return Pack{{}, description}; };
    unsigned char header[16];
    if (size < sizeof(header) || size > maxArchiveBytes || !read(0, header, sizeof(header)))
        return bad("pack size or header");
    if (std::string_view(reinterpret_cast<char*>(header), 4) != "BIGF" ||
        little32(header + 4) != size) return bad("not a supported BIGF archive");
    const auto count = big32(header + 8);
    const auto firstData = big32(header + 12);
    if (!count || count > maxEntries || firstData < sizeof(header) ||
        firstData > size || firstData > maxDirectoryBytes)
        return bad("invalid archive directory bounds");
    std::vector<unsigned char> directory(firstData - sizeof(header));
    if (directory.empty() || !read(sizeof(header), directory.data(), directory.size()))
        return bad("unreadable archive directory");
    Pack result;
    std::size_t cursor = 0;
    for (std::uint32_t i = 0; i < count; ++i) {
        if (directory.size() - cursor < 9) return bad("truncated archive entry");
        const auto offset = big32(directory.data() + cursor);
        const auto length = big32(directory.data() + cursor + 4);
        cursor += 8;
        const auto start = cursor;
        while (cursor < directory.size() && directory[cursor] != 0 && cursor - start < 255) ++cursor;
        if (cursor >= directory.size() || directory[cursor] != 0 || cursor == start)
            return bad("invalid archive entry name");
        const auto path = approvedPath(std::string_view(reinterpret_cast<char*>(directory.data() + start), cursor - start));
        ++cursor;
        if (path.empty()) continue; // Ignore legacy pack extras; never expose them to the engine.
        if (offset < firstData || offset > size || length > size - offset || !length)
            return bad("invalid language asset bounds");
        if (!result.files.emplace(path, Entry{offset, length}).second)
            return bad("duplicate language asset");
    }
    const auto textIt = result.files.find(std::string(textPath));
    if (textIt == result.files.end() || textIt->second.size > maxCsfBytes)
        return bad("missing or oversized generals.csf");
    std::vector<unsigned char> text(textIt->second.size);
    if (!read(textIt->second.offset, text.data(), text.size()) || !validCsf(text))
        return bad("invalid generals.csf");
    for (auto it = result.files.begin(); it != result.files.end();) {
        if (it == textIt) { ++it; continue; }
        const Entry entry = it->second;
        const bool isMovie = it->first.size() > moviePrefix.size() &&
            std::string_view(it->first).substr(0, moviePrefix.size()) == moviePrefix;
        if (isMovie) {
            unsigned char bik[4];
            const bool ok = entry.size >= 44 && read(entry.offset, bik, sizeof(bik)) &&
                ((bik[0] == 'B' && bik[1] == 'I' && bik[2] == 'K') ||
                 (bik[0] == 'K' && bik[1] == 'B' && bik[2] == '2'));
            it = ok ? std::next(it) : result.files.erase(it);
            continue;
        }
        unsigned char wav[12];
        if (entry.size < sizeof(wav) || !read(entry.offset, wav, sizeof(wav)) ||
            std::string_view(reinterpret_cast<char*>(wav), 4) != "RIFF" ||
            std::string_view(reinterpret_cast<char*>(wav + 8), 4) != "WAVE" ||
            little32(wav + 4) < 4 || little32(wav + 4) > entry.size - 8)
            it = result.files.erase(it);
        else
            ++it;
    }
    return result;
}

} // namespace ImperiumLanguagePack
