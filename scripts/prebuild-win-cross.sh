#!/usr/bin/env bash

set -euo pipefail

arch="${1:-x64}"
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
build_root="${repo_root}/.cross-cache/win-cross"

download_node_lib() {
    local node_version="$1"
    local node_dist_arch="$2"
    local output_path="$3"
    local download_url="${NODE_DIST_BASE_URL:-https://nodejs.org/dist}/v${node_version}/${node_dist_arch}/node.lib"

    mkdir -p "$(dirname "$output_path")"
    curl --fail --location --silent --show-error "$download_url" --output "$output_path"
}

build_node_delay_lib() {
    local raw_node_lib="$1"
    local def_path="$2"
    local delay_lib_path="$3"

    if [[ -f "$delay_lib_path" && "$delay_lib_path" -nt "$raw_node_lib" ]]; then
        return 0
    fi

    mkdir -p "$(dirname "$delay_lib_path")"

    {
        echo "LIBRARY node.exe"
        echo "EXPORTS"
        "${target_triple}-nm" --defined-only "$raw_node_lib" 2>/dev/null \
            | awk -v arch="$arch" '
                $2 == "T" {
                    sym = $3
                    if (arch == "ia32" && substr(sym, 1, 1) == "_") {
                        sym = substr(sym, 2)
                    }
                    if (sym ~ /^(napi_|node_api_|deflate|inflate|uncompress|compress|crc32|adler32|zlibVersion|zError)/) {
                        print sym
                    }
                }
            ' \
            | sort -u
    } > "$def_path"

    if [[ ! -s "$def_path" ]] || ! grep -q '^napi_' "$def_path"; then
        echo "Failed to extract Node-API exports from ${raw_node_lib}" >&2
        exit 1
    fi

    "${target_triple}-dlltool" -d "$def_path" -D node.exe --output-delaylib "$delay_lib_path"
}

build_iconv_from_source() {
    local source_dir="$1"
    local install_dir="$2"
    local build_dir="$3"
    local work_source_dir="$4"
    local make_jobs

    if [[ -f "${install_dir}/lib/libiconv.a" && -f "${install_dir}/include/iconv.h" ]]; then
        return 0
    fi

    rm -rf "$build_dir" "$install_dir" "$work_source_dir"
    mkdir -p "$build_dir" "$install_dir" "$(dirname "$work_source_dir")"
    cp -a "$source_dir" "$work_source_dir"

    find "$work_source_dir" -type f -exec perl -pi -e 's/\r$//' {} +

    find "$work_source_dir" \
        -type f \
        \( -name 'config.status' -o -name 'config.cache' -o -name 'config.log' \) \
        -delete

    make_jobs="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)"

    pushd "$build_dir" >/dev/null
    sh "$work_source_dir/configure" \
        --host="$target_triple" \
        --build="$(gcc -dumpmachine)" \
        --prefix="$install_dir" \
        --enable-static \
        --disable-shared \
        --disable-nls
    make -j"$make_jobs"
    make install
    popd >/dev/null
}

case "$arch" in
    x64)
        target_triple="x86_64-w64-mingw32"
        repo_iconv_dir="x64"
        node_dist_arch="win-x64"
        ;;
    ia32)
        target_triple="i686-w64-mingw32"
        repo_iconv_dir="win32"
        node_dist_arch="win-x86"
        ;;
    *)
        echo "Unsupported Windows target architecture: $arch" >&2
        exit 1
        ;;
esac

for tool in "${target_triple}-gcc" "${target_triple}-g++" "${target_triple}-ar" "${target_triple}-nm" "${target_triple}-dlltool" "${target_triple}-strip"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Missing cross-compilation tool: $tool" >&2
        exit 1
    fi
done

export CC="${CC:-${target_triple}-gcc}"
export CXX="${CXX:-${target_triple}-g++}"
export AR="${AR:-${target_triple}-ar}"
export RANLIB="${RANLIB:-${target_triple}-ranlib}"
export STRIP="${STRIP:-${target_triple}-strip}"
export npm_config_platform=win32
export npm_config_arch="$arch"

target_node_version="${PREBUILD_NODE_VERSION:-${npm_config_target:-$(node -p "process.versions.node")}}"
export npm_config_target="$target_node_version"

default_iconv_include="/usr/${target_triple}/include"
default_iconv_lib="/usr/${target_triple}/lib/libiconv.a"
repo_iconv_include="${repo_root}/src/binding/libiconv/include"
repo_iconv_lib_base="${repo_root}/src/binding/libiconv/${repo_iconv_dir}"
iconv_source_dir="${repo_root}/src/binding/libiconv-for-Windows/libiconv"
iconv_stage_dir="${build_root}/libiconv/${arch}"
iconv_stage_include="${iconv_stage_dir}/include"
iconv_stage_lib="${iconv_stage_dir}/lib/libiconv.a"
iconv_build_dir="${build_root}/libiconv-build/${arch}"
iconv_work_source_dir="${build_root}/libiconv-source/${arch}"
repo_node_lib="${repo_root}/src/binding/node-lib/${repo_iconv_dir}/node.lib"
cached_node_lib="${build_root}/node/${target_node_version}/${repo_iconv_dir}/node.lib"
cached_node_def="${build_root}/node/${target_node_version}/${repo_iconv_dir}/node.def"
cached_node_delay_lib="${build_root}/node/${target_node_version}/${repo_iconv_dir}/libnode_delay.a"

if [[ -z "${ICONV_INCLUDE_DIR:-}" && -z "${ICONV_LIB_PATH:-}" && -x "${iconv_source_dir}/configure" ]]; then
    build_iconv_from_source "$iconv_source_dir" "$iconv_stage_dir" "$iconv_build_dir" "$iconv_work_source_dir"
    export ICONV_INCLUDE_DIR="$iconv_stage_include"
    export ICONV_LIB_PATH="$iconv_stage_lib"
fi

if [[ -z "${ICONV_INCLUDE_DIR:-}" && -f "${repo_iconv_include}/iconv.h" ]]; then
    export ICONV_INCLUDE_DIR="$repo_iconv_include"
else
    export ICONV_INCLUDE_DIR="${ICONV_INCLUDE_DIR:-$default_iconv_include}"
fi

if [[ -z "${ICONV_LIB_PATH:-}" && -f "${repo_iconv_lib_base}/libiconv.lib" ]]; then
    export ICONV_LIB_PATH="${repo_iconv_lib_base}/libiconv.lib"
elif [[ -z "${ICONV_LIB_PATH:-}" && -f "${repo_iconv_lib_base}/libiconv.a" ]]; then
    export ICONV_LIB_PATH="${repo_iconv_lib_base}/libiconv.a"
else
    export ICONV_LIB_PATH="${ICONV_LIB_PATH:-$default_iconv_lib}"
fi

if [[ -z "${NODE_LIB_PATH:-}" && -f "${cached_node_lib}" ]]; then
    raw_node_lib="$cached_node_lib"
elif [[ -n "${NODE_LIB_PATH:-}" ]]; then
    raw_node_lib="$NODE_LIB_PATH"
elif download_node_lib "$target_node_version" "$node_dist_arch" "$cached_node_lib"; then
    raw_node_lib="$cached_node_lib"
elif [[ -f "${repo_node_lib}" ]]; then
    raw_node_lib="$repo_node_lib"
else
    echo "Missing Windows node import library and automatic download failed for Node ${target_node_version} (${node_dist_arch})." >&2
    exit 1
fi

if [[ "$raw_node_lib" == *.a ]]; then
    export NODE_LIB_PATH="$raw_node_lib"
else
    build_node_delay_lib "$raw_node_lib" "$cached_node_def" "$cached_node_delay_lib"
    export NODE_LIB_PATH="$cached_node_delay_lib"
fi

npx prebuildify --name node.napi --platform win32 --arch "$arch" --target "$target_node_version" --strip --strip-bin "$STRIP"