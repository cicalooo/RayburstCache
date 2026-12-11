/* Copyright (C) 2026 aria2-next contributors. GPL-2.0-or-later. */
// RayburstCache: unfinished downloads staged in --temp-files-dir.
#include "base/Path.h"
#include "disk/File.h"
#include "options/Options.h"

#include <doctest/doctest.h>

#include <filesystem>
#include <fstream>
#include <string>

using namespace aria2;
namespace fs = std::filesystem;

namespace {
fs::path freshDirectory(const char* name)
{
  const auto directory = fs::temp_directory_path() / name;
  fs::remove_all(directory);
  fs::create_directories(directory);
  return directory;
}

void writeText(const fs::path& path, const std::string& text)
{
  fs::create_directories(path.parent_path());
  std::ofstream(path, std::ios::binary) << text;
}

std::string readText(const fs::path& path)
{
  std::ifstream in(path, std::ios::binary);
  return {std::istreambuf_iterator<char>(in), {}};
}
} // namespace

TEST_CASE("a staged file moves to its destination and frees its staging dir")
{
  const auto root = freshDirectory("rayburstcache-test-move");
  const auto cache = root / "cache";
  const auto staged = cache / "0123456789abcdef" / "model.safetensors";
  const auto destination = root / "models" / "loras" / "model.safetensors";
  writeText(staged, "weights");

  const auto error = moveFileAcrossVolumes(toUtf8(staged), toUtf8(destination),
                                           false, toUtf8(cache));
  CHECK_FALSE(error);
  CHECK(readText(destination) == "weights");
  CHECK_FALSE(fs::exists(staged));
  CHECK_FALSE(fs::exists(staged.parent_path())); // empty staging dir removed
  CHECK(fs::exists(cache));                      // the cache itself stays
  // No hidden copy is left behind next to the destination.
  CHECK_FALSE(fs::exists(destination.parent_path() /
                         ".model.safetensors.aria2-moving"));
  fs::remove_all(root);
}

TEST_CASE("a staged file never replaces an existing destination unasked")
{
  const auto root = freshDirectory("rayburstcache-test-exists");
  const auto staged = root / "cache" / "a" / "file.bin";
  const auto destination = root / "out" / "file.bin";
  writeText(staged, "new");
  writeText(destination, "old");

  CHECK(moveFileAcrossVolumes(toUtf8(staged), toUtf8(destination)) ==
        std::errc::file_exists);
  CHECK(readText(destination) == "old");
  CHECK(fs::exists(staged));

  CHECK_FALSE(moveFileAcrossVolumes(toUtf8(staged), toUtf8(destination), true));
  CHECK(readText(destination) == "new");
  fs::remove_all(root);
}

TEST_CASE("cancelling removes the partial file and empty staging parents only")
{
  const auto root = freshDirectory("rayburstcache-test-cancel");
  const auto cache = root / "cache";
  const auto partial = cache / "fedcba9876543210" / "video.mp4";
  const auto other = cache / "1111111111111111" / "other.bin";
  writeText(partial, "partial");
  writeText(other, "keep");

  CHECK_FALSE(removeFileAndEmptyParents(toUtf8(partial), toUtf8(cache)));
  CHECK_FALSE(fs::exists(partial.parent_path()));
  CHECK(fs::exists(other));
  CHECK(fs::exists(cache));
  fs::remove_all(root);
}

TEST_CASE("--temp-files-dir is resolved from the task's options")
{
  auto global = std::make_shared<Options>();
  Options task(global);
  CHECK(resolveTempFilesDir(task).empty());
  global->set("temp-files-dir", "/mnt/FAST/rayburst/inprogress");
  CHECK(resolveTempFilesDir(task) == "/mnt/FAST/rayburst/inprogress");
  // A task pins its staging directory; a later global change does not move it.
  task.set("temp-files-dir", "/mnt/FAST/rayburst/inprogress");
  global->set("temp-files-dir", "/other/cache");
  CHECK(resolveTempFilesDir(task) == "/mnt/FAST/rayburst/inprogress");
}

TEST_CASE("each destination directory stages in its own cache directory")
{
  const auto a = stagedPath("/cache", "/downloads/a/file.bin", "");
  const auto b = stagedPath("/cache", "/downloads/b/file.bin", "");
  // Same name, different destinations: never the same staged file.
  CHECK(a != b);
  CHECK(fs::path(a).filename() == "file.bin");
  CHECK(fs::path(a).parent_path().parent_path() == fs::path("/cache"));
  // Stable across calls and engine restarts: the record finds its file again.
  CHECK(stagedPath("/cache", "/downloads/a/file.bin", "") == a);
  CHECK(stagedPath("/cache", "/downloads/a/file.bin", ".part") == a + ".part");
}
