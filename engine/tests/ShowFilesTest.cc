/* Copyright (C) 2026 aria2-next contributors. GPL-2.0-or-later. */
#include "app/ShowFiles.h"
#include "base/Error.h"

#include <doctest/doctest.h>

#include <string>

using namespace aria2;

TEST_CASE("--show-files lists a Metalink's files")
{
  const auto out =
      showFiles("f.meta4", R"(<?xml version="1.0" encoding="UTF-8"?>
<metalink xmlns="urn:ietf:params:xml:ns:metalink">
  <file name="pkg.tar"><size>2048</size><url>http://m.test/pkg.tar</url></file>
</metalink>)");
  CHECK(out.find("  1|./pkg.tar\n   |2.0KiB (2,048)\n") != std::string::npos);
}

TEST_CASE("--show-files rejects other content")
{
  CHECK_THROWS_AS(showFiles("page.html", "<html></html>"), Error);
  // BitTorrent is not part of this build: a torrent is just other content.
  CHECK_THROWS_AS(showFiles("t.torrent", "d4:infod4:name3:diree"), Error);
}
