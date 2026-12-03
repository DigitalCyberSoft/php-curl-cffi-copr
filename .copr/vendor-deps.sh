#!/bin/sh
# Bundle curl-impersonate 2.x's build dependencies into its source tree, so
# the RPM %build (which has no network access) can run its CMake superbuild
# offline.
#
# curl-impersonate 2.x builds every dependency itself (BoringSSL, curl,
# nghttp2/3, ngtcp2, c-ares, brotli, zstd, zlib) through CMake
# ExternalProject, each pinned by URL + SHA-256 in CMakeLists.txt, plus
# libidn2 through scripts/build-libidn2.sh. This script:
#   1. resolves every NAME_URL / NAME_URL_HASH pair from CMakeLists.txt with
#      CMake itself (the URLs are built from other variables),
#   2. downloads each archive into vendor/ and checks its SHA-256,
#   3. rewrites NAME_URL to the local copy (ExternalProject still verifies
#      URL_HASH at build time),
#   4. downloads libidn2 the same way; the spec drops it where
#      build-libidn2.sh looks for an already-downloaded archive.
# Anything it cannot resolve is an error, so an upstream layout change fails
# here with a clear message instead of producing a broken SRPM.
#
# Usage: vendor-deps.sh <curl-impersonate source dir>
set -eu

src=${1:?usage: vendor-deps.sh <curl-impersonate source dir>}
cd "$src"
test -f CMakeLists.txt || { echo "ERROR: $src/CMakeLists.txt not found (not curl-impersonate 2.x?)"; exit 1; }
mkdir -p vendor

fetch() { # fetch <url> <file> <sha256-hex>
  curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 -o "$2" "$1" || return 1
  printf '%s  %s\n' "$3" "$2" | sha256sum -c --quiet - || { rm -f "$2"; return 1; }
}

# --- 1-3: CMake ExternalProject dependencies ------------------------------
vars=vendor/.resolve-urls.cmake
grep -E '^set\([A-Z0-9_]+_(VERSION|COMMIT|URL|URL_HASH) "[^"]*"\)$' CMakeLists.txt > "$vars"
cat >> "$vars" <<'EOF'
get_cmake_property(_vars VARIABLES)
foreach(_v IN LISTS _vars)
  # (CMAKE_MATCH_1 is only usable after the MATCHES has run: separate ifs)
  if(_v MATCHES "^(.+)_URL$")
    set(_n "${CMAKE_MATCH_1}")
    if(DEFINED ${_n}_URL_HASH)
      set(_ver "${${_n}_VERSION}")
      if(NOT _ver)
        set(_ver "${${_n}_COMMIT}")
      endif()
      message("${_n}|${${_v}}|${${_n}_URL_HASH}|${_ver}")
    endif()
  endif()
endforeach()
EOF
cmake -P "$vars" 2> vendor/deps.list
rm -f "$vars"
grep -q '^BORINGSSL|' vendor/deps.list && grep -q '^CURL|' vendor/deps.list || {
  echo "ERROR: could not resolve the BoringSSL/curl URLs from CMakeLists.txt:"
  cat vendor/deps.list
  exit 1
}

while IFS='|' read -r name url hash ver; do
  case "$hash" in
    SHA256=*) sha=${hash#SHA256=} ;;
    *) echo "ERROR: $name: unsupported hash '$hash'"; exit 1 ;;
  esac
  base=$(echo "$name" | tr 'A-Z' 'a-z')-$(basename "$url")
  echo "  $name: $url"
  fetch "$url" "vendor/$base" "$sha" || { echo "ERROR: download/verify failed for $name"; exit 1; }
  # set(NAME_URL "...") -> set(NAME_URL "${CMAKE_SOURCE_DIR}/vendor/<file>")
  sed -i "s|^set(${name}_URL \".*\")\$|set(${name}_URL \"\${CMAKE_SOURCE_DIR}/vendor/${base}\")|" CMakeLists.txt
  grep -q "^set(${name}_URL \"\${CMAKE_SOURCE_DIR}/vendor/${base}\")\$" CMakeLists.txt || {
    echo "ERROR: could not point ${name}_URL at vendor/${base}"; exit 1; }
done < vendor/deps.list

# Every ExternalProject must now build from vendor/ - nothing may still fetch.
if grep -nE '^\s*(URL|GIT_REPOSITORY)\s+"?(https?|git)://' CMakeLists.txt; then
  echo "ERROR: CMakeLists.txt still has network sources (above)"; exit 1
fi
if grep -nE '^set\([A-Z0-9_]+_URL "https?://' CMakeLists.txt; then
  echo "ERROR: unresolved dependency URLs (above)"; exit 1
fi

# --- 4: libidn2 (scripts/build-libidn2.sh) --------------------------------
idn=scripts/build-libidn2.sh
test -f "$idn" || { echo "ERROR: $idn not found"; exit 1; }
libidn2_version=$(sed -n 's/^libidn2_version="\(.*\)"$/\1/p' "$idn")
libidn2_sha256=$(sed -n 's/^libidn2_sha256="\(.*\)"$/\1/p' "$idn")
libidn2_urls=$(sed -n 's/^libidn2_urls="\(.*\)"$/\1/p' "$idn" | sed "s/\$libidn2_version/$libidn2_version/g")
[ -n "$libidn2_version" ] && [ -n "$libidn2_sha256" ] && [ -n "$libidn2_urls" ] || {
  echo "ERROR: could not read libidn2 version/hash/URLs from $idn"; exit 1; }
echo "  LIBIDN2: $libidn2_version"
ok=
for u in $libidn2_urls; do
  if fetch "$u" "vendor/libidn2-$libidn2_version.tar.gz" "$libidn2_sha256"; then ok=1; break; fi
done
[ -n "$ok" ] || { echo "ERROR: could not download libidn2 $libidn2_version"; exit 1; }
echo "LIBIDN2|-|SHA256=$libidn2_sha256|$libidn2_version" >> vendor/deps.list

echo "  vendored $(wc -l < vendor/deps.list) dependencies ($(du -sh vendor | cut -f1))"
