/* Copyright (C) 2026 aria2-next contributors. GPL-2.0-or-later. */
#pragma once

#include <string>
#include <string_view>

namespace aria2 {

// What --show-files prints for one Metalink document, in aria2's layout: a
// header and an "idx|path/length" table. Throws Error(MetalinkParse) for
// malformed content and Error(Option) when the content is not a Metalink.
std::string showFiles(std::string_view name, std::string_view content);

} // namespace aria2
