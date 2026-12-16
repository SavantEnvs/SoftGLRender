#!/usr/bin/env bash
#
# mayhem/test.sh — known-answer tests for SoftGLRender's file loaders (upstream ships no test suite).
# Runs build/mayhem/softgl_selftest (built by build.sh with normal flags) over bundled assets and
# diffs its output against golden files in mayhem/test-fixtures/*.expected: mesh/primitive/vertex
# counts, bounds, material texture sizes and wrap modes (ModelLoader), and image size + pixel
# checksum (ImageUtils::readImageRGBA). A neutered program prints nothing and fails every case.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"
: "${SRC:=/mayhem}"
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

BIN="$SRC/build/mayhem/softgl_selftest"
FIX="$SRC/mayhem/test-fixtures"
if [ ! -x "$BIN" ]; then
  echo "missing $BIN — run mayhem/build.sh first" >&2
  emit_ctrf softgl-selftest 0 1
  exit 1
fi

# name | mode | input
CASES=(
  "cube_gltf|model|assets/Cube/Cube.gltf"
  "cube_wrap_gltf|model|mayhem/test-fixtures/cube_wrap.gltf"
  "brickwall_obj|model|assets/Brickwall/brickwall.obj"
  "boxtextured_glb|model|third_party/assimp/test/models/glTF2/BoxTextured-glTF-Binary/BoxTextured.glb"
  "boxtextured_gltf1|model|third_party/assimp/test/models/glTF/BoxTextured-glTF-Embedded/BoxTextured.gltf"
  "metalrough_png|image|assets/Cube/Cube_MetallicRoughness.png"
  "tex_png|image|mayhem/fuzz_read_image/testsuite/tex.png"
  "tiny_tga|image|mayhem/fuzz_read_image/testsuite/tiny.tga"
  "tiny_ppm|image|mayhem/fuzz_read_image/testsuite/tiny.ppm"
  "flare_jpg|image|mayhem/fuzz_read_image/testsuite/flare.jpg"
)

passed=0; failed=0
for c in "${CASES[@]}"; do
  IFS='|' read -r name mode input <<< "$c"
  actual=$("$BIN" "$mode" "$input" 2>/dev/null)
  if [ -n "$actual" ] && diff -u "$FIX/$name.expected" <(printf '%s\n' "$actual"); then
    echo "PASS $name"; passed=$((passed + 1))
  else
    echo "FAIL $name"; failed=$((failed + 1))
  fi
done

emit_ctrf softgl-selftest "$passed" "$failed"
