function(aria2_import_dependency target header)
  set(options)
  set(one_value_args)
  set(multi_value_args LIBRARIES DEFINITIONS)
  cmake_parse_arguments(DEPENDENCY
    "${options}" "${one_value_args}" "${multi_value_args}" ${ARGN})

  string(MAKE_C_IDENTIFIER "${target}" identifier)
  string(TOUPPER "${identifier}" identifier)
  set(include_variable "ARIA2_${identifier}_INCLUDE_DIR")
  set(library_variable "ARIA2_${identifier}_LIBRARY")
  unset(${include_variable} CACHE)
  unset(${library_variable} CACHE)

  # RayburstCache: a library built into ARIA2_DEPENDENCY_ROOT (the static
  # GPAC) wins; everything else comes from the system (curl, OpenSSL, SQLite,
  # FFmpeg, Expat, zlib), as on Arch Linux.
  find_path(${include_variable}
    NAMES "${header}"
    HINTS "${ARIA2_DEPENDENCY_ROOT}/include"
    REQUIRED)
  find_library(${library_variable}
    NAMES ${DEPENDENCY_LIBRARIES}
    HINTS "${ARIA2_DEPENDENCY_ROOT}/lib"
    REQUIRED)

  add_library(${target} UNKNOWN IMPORTED)
  set_target_properties(${target} PROPERTIES
    IMPORTED_LOCATION "${${library_variable}}"
    INTERFACE_INCLUDE_DIRECTORIES "${${include_variable}}")
  if(DEPENDENCY_DEFINITIONS)
    set_property(TARGET ${target} PROPERTY
      INTERFACE_COMPILE_DEFINITIONS "${DEPENDENCY_DEFINITIONS}")
  endif()
endfunction()

aria2_import_dependency(aria2::zlib zlib.h
  LIBRARIES z zs zlibstatic)
aria2_import_dependency(aria2::expat expat.h
  LIBRARIES expat libexpat)
aria2_import_dependency(aria2::sqlite sqlite3.h
  LIBRARIES sqlite3)
aria2_import_dependency(aria2::gpac gpac/dash.h
  LIBRARIES gpac_static
  DEFINITIONS "$<$<COMPILE_LANGUAGE:CXX>:GPAC_ALLOW_UNSAFE_STRFUNC>")
foreach(component avformat avcodec swresample avutil)
  # FFmpeg's C headers require integer constant macros for C++ consumers.
  aria2_import_dependency(aria2::${component} lib${component}/version.h
    LIBRARIES ${component}
    DEFINITIONS "$<$<COMPILE_LANGUAGE:CXX>:__STDC_CONSTANT_MACROS>")
endforeach()

# System curl and OpenSSL. libtorrent (BitTorrent) is not part of this build.
find_package(OpenSSL REQUIRED)
find_package(CURL REQUIRED)
find_package(Threads REQUIRED)

add_library(aria2_spdlog INTERFACE)
add_library(spdlog::spdlog_header_only ALIAS aria2_spdlog)
target_include_directories(aria2_spdlog INTERFACE
  ${CMAKE_CURRENT_SOURCE_DIR}/third_party/spdlog/include)
target_compile_definitions(aria2_spdlog INTERFACE
  SPDLOG_DISABLE_DEFAULT_LOGGER
  SPDLOG_NO_THREAD_ID
  SPDLOG_PREVENT_CHILD_FD)
target_link_libraries(aria2_spdlog INTERFACE Threads::Threads)
if(WIN32)
  target_compile_definitions(aria2_spdlog INTERFACE
    SPDLOG_UTF8_TO_WCHAR_CONSOLE
    SPDLOG_WCHAR_FILENAMES)
endif()
