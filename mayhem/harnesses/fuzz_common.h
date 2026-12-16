// Shared helpers for the SoftGLRender fuzz harnesses (Mayhem integration layer).
#pragma once
#include <cstdio>
#include <cstdlib>
#include <string>
#include "Base/Logger.h"

namespace softgl_fuzz {

// A fixed 4x2 RGBA PNG. Model inputs that name "tex.png" as a texture get it, so the
// texture-loading path (stb_image + Buffer<RGBA> conversion + wrap modes) runs.
static const unsigned char kTexPng[] = {0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a,0x00,0x00,0x00,0x0d,0x49,0x48,0x44,0x52,0x00,0x00,0x00,0x04,0x00,0x00,0x00,0x02,0x08,0x06,0x00,0x00,0x00,0x7f,0xa8,0x7d,0x63,0x00,0x00,0x00,0x2a,0x49,0x44,0x41,0x54,0x78,0x9c,0x05,0xc1,0x51,0x01,0x00,0x30,0x04,0x40,0xc1,0xf7,0x3d,0x2c,0x91,0x38,0x42,0x08,0x26,0x1e,0xb6,0x3b,0xe0,0x3c,0x47,0x36,0xd1,0x29,0xac,0x21,0xe4,0x79,0xe8,0x66,0xd8,0x54,0xdc,0xfe,0xb9,0xb2,0x0c,0xad,0x2b,0xf1,0xf6,0x42,0x00,0x00,0x00,0x00,0x49,0x45,0x4e,0x44,0xae,0x42,0x60,0x82};

// The obj target's fixed sibling material library: an OBJ input that says
// "mtllib material.mtl" gets textured materials with explicit clamp map modes.
static const char kMaterialMtl[] =
    "newmtl Material\n"
    "Ka 1.0 1.0 1.0\nKd 1.0 1.0 1.0\nKs 0.0 0.0 0.0\nd 1.0\nillum 2\n"
    "map_Kd -clamp on tex.png\n"
    "map_bump tex.png\n"
    "map_Ke tex.png\n";

static void quietLog(void *, int, const char *) {}

static bool writeFile(const std::string &path, const void *data, size_t size) {
  FILE *f = fopen(path.c_str(), "wb");
  if (!f) return false;
  bool ok = size == 0 || fwrite(data, 1, size, f) == size;
  return fclose(f) == 0 && ok;
}

// A private scratch directory under $TMPDIR (default /tmp), created once per process.
// The fixed files written here at start-up are never modified; only the input file is
// rewritten for every input.
static std::string makeScratchDir() {
  const char *t = getenv("TMPDIR");
  std::string tmpl = std::string((t && *t) ? t : "/tmp") + "/softgl_fuzz_XXXXXX";
  if (!mkdtemp(&tmpl[0])) {
    perror("mkdtemp");
    abort();
  }
  if (!writeFile(tmpl + "/tex.png", kTexPng, sizeof(kTexPng)) ||
      !writeFile(tmpl + "/material.mtl", kMaterialMtl, sizeof(kMaterialMtl) - 1)) {
    perror("write fixture");
    abort();
  }
  // The project logs every load at DEBUG level to stdout; silence it (set once, never
  // changed by an input).
  SoftGL::Logger::setLogFunc(nullptr, quietLog);
  return tmpl;
}

}  // namespace softgl_fuzz
