/* Copyright (C) 2026 aria2-next contributors. GPL-2.0-or-later. */
#pragma once

#include "options/Options.h"

#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace aria2 {

class Engine;
class Task;

using OptionPairs = std::vector<std::pair<std::string, std::string>>;

// A per-task option layer over the global options. Unknown names fail;
// options that cannot be set per task are ignored, as aria2 does.
std::shared_ptr<Options> taskOptions(Engine& engine, const OptionPairs& pairs);

// URIs of one resource (HTTP(S), FTP or SFTP mirrors), a local .metalink path,
// or an HLS/DASH manifest. Thunder links are unwrapped to the URI they carry.
std::vector<std::shared_ptr<Task>> createTasks(Engine& engine,
                                               std::vector<std::string> uris,
                                               std::shared_ptr<Options> options);
std::vector<std::shared_ptr<Task>>
createMetalinkTasks(Engine& engine, const std::string& metalink,
                    std::shared_ptr<Options> options);

// Starts downloaded .metalink files as tasks according to follow-metalink.
void installFollower(Engine& engine);

} // namespace aria2
