/* Copyright (C) 2026 aria2-next contributors. GPL-2.0-or-later. */
#include "core/Factory.h"

#include "base/Error.h"
#include "base/Log.h"
#include "base/Path.h"
#include "base/Text.h"
#include "base/Uri.h"
#include "core/Engine.h"
#include "disk/File.h"
#include "http/HttpTask.h"
#include "http/Metalink.h"
#include "media/MediaTask.h"
#include "state/StateStore.h"

#include <algorithm>
#include <optional>

namespace aria2 {

std::shared_ptr<Options> taskOptions(Engine& engine, const OptionPairs& pairs)
{
  auto options = std::make_shared<Options>(engine.sharedGlobal());
  for (const auto& [name, value] : pairs) {
    const auto* spec = findOption(name);
    if (spec && !(spec->scope & scope::Task)) {
      continue;
    }
    options->add(name, value);
  }
  return options;
}

namespace {

Gid assignGid(Engine& engine, Options& options)
{
  if (!options.blank("gid")) {
    const auto gid = parseGid(options.get("gid"));
    if (!gid) {
      fail(ErrorCode::Option, "Invalid GID {}", options.get("gid"));
    }
    if (engine.find(*gid)) {
      fail(ErrorCode::Option, "GID {} is already in use", options.get("gid"));
    }
    options.erase("gid");
    return *gid;
  }
  Gid gid;
  do {
    gid = newGid();
  } while (engine.find(gid));
  return gid;
}

bool isHttp(const std::string& scheme)
{
  return scheme == "http" || scheme == "https" || scheme == "sftp";
}

// "1-5,8" as 1-based file indexes. Error(Option) for malformed text or
// indexes outside 1..fileCount.
std::vector<int> parseSelection(std::string_view value, int fileCount)
{
  std::vector<int> result;
  for (const auto& part : text::split(value, ',')) {
    const auto item = text::trim(part);
    if (item.empty()) {
      continue;
    }
    const auto dash = item.find('-');
    const auto first = text::toInt(item.substr(0, dash));
    const auto last = dash == std::string_view::npos
                          ? first
                          : text::toInt(item.substr(dash + 1));
    if (!first || !last || *first < 1 || *last < *first || *last > fileCount) {
      fail(ErrorCode::Option, "Invalid select-file entry {} for {} file(s)",
           item, fileCount);
    }
    for (auto index = *first; index <= *last; ++index) {
      result.push_back(static_cast<int>(index));
    }
  }
  std::sort(result.begin(), result.end());
  result.erase(std::unique(result.begin(), result.end()), result.end());
  return result;
}

std::vector<std::shared_ptr<Task>>
localFileTasks(Engine& engine, const std::string& path,
               std::shared_ptr<Options> options)
{
  const auto content = readFile(path);
  if (!content) {
    fail(ErrorCode::FileOpen, "Cannot read {}", path);
  }
  return createMetalinkTasks(engine, *content, std::move(options));
}

} // namespace

std::vector<std::shared_ptr<Task>> createTasks(Engine& engine,
                                               std::vector<std::string> uris,
                                               std::shared_ptr<Options> options)
{
  if (uris.empty()) {
    fail(ErrorCode::Option, "No URI to download");
  }
  std::vector<std::string> mirrors;
  for (auto& uri : uris) {
    if (uri::isThunder(uri)) {
      auto carried = uri::unwrapThunder(uri);
      if (!carried) {
        fail(ErrorCode::Option, "Invalid Thunder link: {}", uri::redact(uri));
      }
      uri = std::move(*carried);
    }
    // Local .metalink files, as sessions also name them. A Windows path would
    // otherwise parse as a URL with a drive-letter scheme.
    if (fileExists(uri)) {
      return localFileTasks(engine, uri, std::move(options));
    }
    const auto parts = uri::parse(uri);
    const auto scheme = parts ? parts->scheme : std::string();
    if (isHttp(scheme)) {
      mirrors.push_back(std::move(uri));
      continue;
    }
    if (scheme == "file" && fileExists(text::percentDecode(parts->path))) {
      return localFileTasks(engine, text::percentDecode(parts->path),
                            std::move(options));
    }
    fail(ErrorCode::Option, "Unsupported URI: {}", uri::redact(uri));
  }
  const auto gid = assignGid(engine, *options);
  if (media::MediaTask::handles(mirrors.front(), *options)) {
    if (mirrors.size() > 1) {
      fail(ErrorCode::Option, "A media presentation has one source URI");
    }
    return {std::make_shared<media::MediaTask>(engine, gid, std::move(options),
                                               std::move(mirrors.front()))};
  }
  return {std::make_shared<http::HttpTask>(engine, gid, std::move(options),
                                           std::move(mirrors))};
}

void installFollower(Engine& engine)
{
  engine.setFollower([&engine](Task& finished) {
    const auto* download = dynamic_cast<const http::HttpTask*>(&finished);
    if (!download) {
      return;
    }
    const auto& path = download->path();
    const bool metalink = http::isMetalink(path, download->contentType());
    const auto mode = finished.options().get("follow-metalink");
    if (!metalink || mode == "false") {
      return;
    }
    try {
      const auto content = readFile(path);
      if (!content) {
        fail(ErrorCode::FileOpen, "Cannot read {}", path);
      }
      // Followers inherit the download's options except its own identity.
      auto options = std::make_shared<Options>(engine.sharedGlobal());
      for (const auto& [name, value] : finished.options().own()) {
        if (name != "out" && name != "gid" && name != "checksum") {
          options->set(name, value);
        }
      }
      auto tasks = createMetalinkTasks(engine, *content, std::move(options));
      for (const auto& task : tasks) {
        task->following = finished.gid();
        finished.followedBy.push_back(task->gid());
      }
      if (mode == "mem") {
        removeFile(path);
      }
      for (auto& task : tasks) {
        engine.add(std::move(task));
      }
    }
    catch (const Error& error) {
      log::error("Cannot follow {}: {}", path, error.what());
    }
  });
}

// Each file of a Metalink becomes an HTTP task over its mirrors, verified by
// the strongest whole-file hash. select-file chooses files by position.
std::vector<std::shared_ptr<Task>>
createMetalinkTasks(Engine& engine, const std::string& metalink,
                    std::shared_ptr<Options> options)
{
  const auto files = http::parseMetalink(metalink);
  std::vector<int> selection;
  if (!options->blank("select-file")) {
    selection = parseSelection(options->get("select-file"),
                                   static_cast<int>(files.size()));
  }
  std::vector<std::shared_ptr<Task>> tasks;
  for (size_t i = 0; i < files.size(); ++i) {
    if (!selection.empty() &&
        std::find(selection.begin(), selection.end(),
                  static_cast<int>(i + 1)) == selection.end()) {
      continue;
    }
    const auto& file = files[i];
    auto own = std::make_shared<Options>(engine.sharedGlobal());
    for (const auto& [name, value] : options->own()) {
      if (name != "out" && name != "select-file" &&
          (name != "gid" || tasks.empty())) {
        own->set(name, value);
      }
    }
    own->set("out", file.name);
    if (!file.checksum.empty()) {
      own->set("checksum", file.checksum);
    }
    for (auto& task : createTasks(engine, file.urls, std::move(own))) {
      if (auto http = std::dynamic_pointer_cast<http::HttpTask>(task)) {
        http->setMetalink(file.size, file.pieces);
      }
      tasks.push_back(std::move(task));
    }
  }
  return tasks;
}

} // namespace aria2
