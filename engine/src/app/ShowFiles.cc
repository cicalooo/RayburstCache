/* Copyright (C) 2026 aria2-next contributors. GPL-2.0-or-later. */
#include "app/ShowFiles.h"

#include "base/Error.h"
#include "base/Path.h"
#include "base/Text.h"
#include "http/Metalink.h"

#include <spdlog/fmt/fmt.h>

#include <cstdint>
#include <string>
#include <vector>

namespace aria2 {

namespace {

constexpr std::string_view rule = "---+----------------------------------------"
                                  "-----------------------------------\n";

struct Entry {
  std::string path;
  int64_t length = -1; // unknown
};

// 1234567 -> "1,234,567", the exact count next to the abbreviated size.
std::string grouped(int64_t value)
{
  auto digits = std::to_string(value);
  for (auto at = static_cast<int>(digits.size()) - 3; at > 0; at -= 3) {
    digits.insert(static_cast<size_t>(at), 1, ',');
  }
  return digits;
}

std::string sizeText(int64_t bytes)
{
  return fmt::format("{} ({})", text::formatSize(bytes), grouped(bytes));
}

void appendTable(std::string& out, const std::vector<Entry>& entries)
{
  out += "Files:\nidx|path/length\n";
  out += "===+================================================================="
         "==========\n";
  int index = 0;
  for (const auto& entry : entries) {
    out += fmt::format("{:>3}|./{}\n", ++index, entry.path);
    out += fmt::format("   |{}\n", entry.length < 0 ? std::string("unknown")
                                                    : sizeText(entry.length));
    out += rule;
  }
}

std::string metalinkListing(std::string_view content)
{
  std::vector<Entry> entries;
  for (const auto& file : http::parseMetalink(content)) {
    entries.push_back({file.name, file.size});
  }
  std::string out;
  appendTable(out, entries);
  return out;
}

} // namespace

std::string showFiles(std::string_view name, std::string_view content)
{
  auto out = fmt::format(">>> Printing the contents of file '{}'...\n", name);
  if (http::isMetalink(name, {}) ||
      content.find("<metalink") != std::string_view::npos) {
    return out + metalinkListing(content);
  }
  fail(ErrorCode::Option, "{} is not a Metalink file", name);
}

} // namespace aria2
