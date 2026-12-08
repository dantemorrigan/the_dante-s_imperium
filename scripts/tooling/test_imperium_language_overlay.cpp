// Standalone parser smoke: clang++ -std=c++17 -I Core/GameEngine/Include scripts/tooling/test_imperium_language_overlay.cpp -o /tmp/imperium-language-overlay-smoke && /tmp/imperium-language-overlay-smoke
#include "Common/ImperiumLanguagePack.h"
#include <cassert>
#include <cstring>

using Bytes = std::vector<unsigned char>;
using Item = std::pair<std::string, Bytes>;
namespace lp = ImperiumLanguagePack;

static void put32(Bytes& data, std::uint32_t val, bool big = false) {
    for (unsigned i = 0; i != 4; ++i) data.push_back(static_cast<unsigned char>(val >> ((big ? 3 - i : i) * 8)));
}
static Bytes stringTable() {
    Bytes out;
    for (auto v : {0x43534620u, 3u, 1u, 1u, 0u, 0u, 0x4c424c20u, 1u, 8u}) put32(out, v);
    const std::string label = "GUI:Exit";
    out.insert(out.end(), label.begin(), label.end());
    put32(out, 0x53545220);
    const std::u16string text = u"Выход";
    put32(out, static_cast<std::uint32_t>(text.size()));
    for (char16_t ch : text) {
        out.push_back(static_cast<unsigned char>(~ch));
        out.push_back(static_cast<unsigned char>((~ch) >> 8));
    }
    return out;
}
static Bytes optionalWave() {
    return {'R','I','F','F', 38,0,0,0, 'W','A','V','E','f','m','t',' ', 16,0,0,0,
            1,0,1,0, 0x40,0x1f,0,0,0x80,0x3e,0,0, 2,0,16,0, 'd','a','t','a',2,0,0,0, 0,0};
}
static Bytes big(std::initializer_list<Item> items) {
    std::uint32_t start = 16, payload = 0;
    for (const auto& pair : items) {
        start += 9 + pair.first.size();
        payload += pair.second.size();
    }
    Bytes data{'B','I','G','F'};
    put32(data, start + payload);
    put32(data, items.size(), true);
    put32(data, start, true);
    std::uint32_t offset = start;
    for (const auto& pair : items) {
        put32(data, offset, true);
        put32(data, pair.second.size(), true);
        data.insert(data.end(), pair.first.begin(), pair.first.end());
        data.push_back(0);
        offset += pair.second.size();
    }
    for (const auto& pair : items)
        data.insert(data.end(), pair.second.begin(), pair.second.end());
    return data;
}
static lp::Pack read(const Bytes& data) {
    return lp::readPack(data.size(), [&](std::uint32_t offset, void* dest, std::size_t count) {
        if (offset > data.size() || count > data.size() - offset) return false;
        std::memcpy(dest, data.data() + offset, count);
        return true;
    });
}
int main() {
    const auto csf = stringTable();
    const auto wave = optionalWave();
    const auto pack = big({{"Data\\Russian\\Generals.CSF", csf}, {"data/audio/speech/Russian/Test.wav", wave},
        {"data/audio/sounds/russian/BAD.wav", {1,2}}, {"data/audio/sounds", wave}, {"data/ini/Weapon.ini", csf},
        {"data/audio/sounds/english/../../attack.wav", wave}, {"data/audio/speech/english/hidden.exe", wave}});
    const auto ok = read(pack);
    assert(!ok.error && ok.files.size() == 2);
    assert(ok.files.count("data/english/generals.csf") && ok.files.count("data/audio/speech/english/test.wav"));
    const auto first = ok.files.at("data/english/generals.csf");
    assert(std::equal(csf.begin(), csf.end(), pack.begin() + first.offset));
    assert(lp::validCsf(csf));
    Bytes badCount = csf;
    badCount[8] = 2;
    assert(read(big({{"data/english/generals.csf",badCount}})).error);
    Bytes extra = csf; extra.push_back(0);
    assert(read(big({{"data/english/generals.csf",extra}})).error);
    Bytes length = csf;
    length[32] = 255; length[33] = 255;
    assert(read(big({{"data/english/generals.csf",length}})).error);
    assert(read(big({{"data/english/generals.csf",csf}, {"data/russian/generals.csf",csf}})).error);
    assert(!read(big({{"data/english/generals.csf",csf}})).error);
    assert(read(big({{"data/audio/sounds/english/test.wav",wave}})).error);
    auto truncated = pack; truncated.resize(truncated.size() - 3);
    assert(read(truncated).error);
    auto directory = pack; directory[12] = 255;
    assert(read(directory).error);
}
