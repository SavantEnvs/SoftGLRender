#!/usr/bin/env bash
#
# mayhem/build.sh — build SoftGLRender's fuzz harnesses and the known-answer probe for test.sh.
#
# Upstream's CMakeLists.txt builds only the GUI viewer (GLFW + OpenGL + Vulkan, needs a display),
# so this builds the parts that read untrusted files directly:
#   * the vendored assimp (third_party/assimp, OBJ + glTF importers only — upstream's own options),
#     out of tree under build/mayhem/ (gitignored), and
#   * the project's own model/image loading sources (src/Viewer/ModelLoader.cpp, Material.cpp,
#     src/Base/*.cpp), compiled into each harness.
# Two configurations: sanitized + SanCov for the fuzzers (assimp is bundled code the project's
# loader drives, so it is instrumented too), and the project's normal flags for the selftest.
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
B="$SRC/build/mayhem"          # build/ is in upstream's .gitignore, so `git clean -ffdX` removes it
mkdir -p "$B"

# Coverage instrumentation for the fuzzed code, unconditionally (also with empty SANITIZER_FLAGS).
FUZZ_FLAGS="$SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS"

ASSIMP_OPTS=(
  -G Ninja
  -DCMAKE_BUILD_TYPE=Release
  -DBUILD_SHARED_LIBS=OFF
  -DASSIMP_NO_EXPORT=ON
  -DASSIMP_BUILD_TESTS=OFF
  -DASSIMP_INSTALL=OFF
  -DASSIMP_BUILD_ASSIMP_TOOLS=OFF
  -DASSIMP_BUILD_SAMPLES=OFF
  -DASSIMP_BUILD_ZLIB=ON
  -DASSIMP_BUILD_ALL_IMPORTERS_BY_DEFAULT=FALSE
  -DASSIMP_BUILD_OBJ_IMPORTER=TRUE
  -DASSIMP_BUILD_GLTF_IMPORTER=TRUE
  -DASSIMP_WARNINGS_AS_ERRORS=OFF
  -DASSIMP_INJECT_DEBUG_POSTFIX=OFF
)

# 1) assimp, sanitized + SanCov (fuzz build)
cmake -S third_party/assimp -B "$B/assimp-fuzz" "${ASSIMP_OPTS[@]}" \
  -DCMAKE_C_FLAGS="$FUZZ_FLAGS" -DCMAKE_CXX_FLAGS="$FUZZ_FLAGS" \
  -DCMAKE_C_FLAGS_RELEASE="-O1" -DCMAKE_CXX_FLAGS_RELEASE="-O1"
cmake --build "$B/assimp-fuzz" -j"$MAYHEM_JOBS"

# 2) assimp, normal flags (selftest build)
cmake -S third_party/assimp -B "$B/assimp-test" "${ASSIMP_OPTS[@]}" \
  -DCMAKE_C_FLAGS="$COVERAGE_FLAGS" -DCMAKE_CXX_FLAGS="$COVERAGE_FLAGS"
cmake --build "$B/assimp-test" -j"$MAYHEM_JOBS"

assimp_libs() {  # <build dir>
  local lib zlib
  lib=$(find "$1" -name 'libassimp*.a' | head -n1)
  zlib=$(find "$1" -name 'libzlibstatic*.a' | head -n1)
  echo "$lib $zlib"
}

INC=(-I"$SRC/src" -I"$SRC/third_party/glm" -I"$SRC/third_party/stb/include" -I"$SRC/third_party/json11"
     -I"$SRC/third_party/md5" -I"$SRC/third_party/assimp/include" -I"$SRC/mayhem/harnesses")
# Upstream's CMake adds -DSOFTGL_SIMD_OPT -mavx2 -mfma; they only matter for the renderer (not
# built here), so they are left out and the targets also run on fuzz hosts without AVX2.
CXXSTD="-std=c++11"
LOADER_SRCS=("$SRC/src/Viewer/ModelLoader.cpp" "$SRC/src/Viewer/Material.cpp"
             "$SRC/src/Base/ImageUtils.cpp" "$SRC/src/Base/Logger.cpp" "$SRC/src/Base/Geometry.cpp")
IMAGE_SRCS=("$SRC/src/Base/ImageUtils.cpp" "$SRC/src/Base/Logger.cpp")

# 3) project objects, sanitized + SanCov
mkdir -p "$B/obj-fuzz" "$B/obj-test"
compile_set() {  # <outdir> <flags> <inc-extra> srcs...   -> object paths in OBJS
  local out="$1" flags="$2" extra="$3"; shift 3
  local s o
  OBJS=()
  for s in "$@"; do
    o="$out/$(basename "${s%.*}").o"
    # shellcheck disable=SC2086
    $CXX $CXXSTD $flags "${INC[@]}" $extra -c "$s" -o "$o"
    OBJS+=("$o")
  done
}
FUZZ_INC="-I$B/assimp-fuzz/include"
TEST_INC="-I$B/assimp-test/include"
compile_set "$B/obj-fuzz" "$FUZZ_FLAGS" "$FUZZ_INC" "${LOADER_SRCS[@]}"; LOADER_FUZZ_OBJS=("${OBJS[@]}")
IMAGE_FUZZ_OBJS=("$B/obj-fuzz/ImageUtils.o" "$B/obj-fuzz/Logger.o")
# shellcheck disable=SC2086
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$B/lsan_off.o"
# shellcheck disable=SC2086
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -x c -c "$STANDALONE_FUZZ_MAIN" -o "$B/standalone_main.o"
read -r -a ASSIMP_FUZZ <<< "$(assimp_libs "$B/assimp-fuzz")"
read -r -a ASSIMP_TEST <<< "$(assimp_libs "$B/assimp-test")"

link_pair() {  # <name> <harness.cc> <defines> objs...
  local name="$1" h="$2" defs="$3"; shift 3
  # shellcheck disable=SC2086
  $CXX $CXXSTD $SANITIZER_FLAGS $DEBUG_FLAGS $defs "${INC[@]}" $FUZZ_INC -c "$h" -o "$B/$name.o"
  # shellcheck disable=SC2086
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$B/$name.o" "$@" "$B/lsan_off.o" \
    -lpthread -lm -o "$SRC/$name"
  # shellcheck disable=SC2086
  $CXX $SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS "$B/standalone_main.o" "$B/$name.o" "$@" \
    "$B/lsan_off.o" -lpthread -lm -o "$SRC/$name-standalone"
}

# 4) harnesses: libFuzzer binary + standalone reproducer each
link_pair fuzz_load_gltf "$SRC/mayhem/harnesses/fuzz_load_model.cc" '-DFUZZ_EXT=".gltf"' \
  "${LOADER_FUZZ_OBJS[@]}" "${ASSIMP_FUZZ[@]}"
link_pair fuzz_load_glb "$SRC/mayhem/harnesses/fuzz_load_model.cc" '-DFUZZ_EXT=".glb"' \
  "${LOADER_FUZZ_OBJS[@]}" "${ASSIMP_FUZZ[@]}"
link_pair fuzz_load_obj "$SRC/mayhem/harnesses/fuzz_load_model.cc" '-DFUZZ_EXT=".obj"' \
  "${LOADER_FUZZ_OBJS[@]}" "${ASSIMP_FUZZ[@]}"
link_pair fuzz_read_image "$SRC/mayhem/harnesses/fuzz_read_image.cc" '' "${IMAGE_FUZZ_OBJS[@]}"

# 5) selftest (known-answer probe for test.sh), project's normal flags
compile_set "$B/obj-test" "-O2 $COVERAGE_FLAGS" "$TEST_INC" "${LOADER_SRCS[@]}"; LOADER_TEST_OBJS=("${OBJS[@]}")
# shellcheck disable=SC2086
$CXX $CXXSTD -O2 $COVERAGE_FLAGS "${INC[@]}" $TEST_INC "$SRC/mayhem/harnesses/selftest.cc" \
  "${LOADER_TEST_OBJS[@]}" "${ASSIMP_TEST[@]}" -lpthread -lm -o "$B/softgl_selftest"

ls -la "$SRC"/fuzz_* "$B/softgl_selftest"
