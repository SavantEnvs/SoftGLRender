// Fuzz SoftGL::ImageUtils::readImageRGBA(path): the reader every model texture goes
// through (stb_image's png/jpg/tga/bmp/gif/psd/hdr/pic/pnm decoders plus the project's
// channel conversion into a Buffer<RGBA>).
#include <cstddef>
#include <cstdint>
#include <string>

#include "Base/ImageUtils.h"
#include "fuzz_common.h"

static std::string gDir;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
  gDir = softgl_fuzz::makeScratchDir();
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  if (gDir.empty()) gDir = softgl_fuzz::makeScratchDir();
  const std::string path = gDir + "/image";
  if (!softgl_fuzz::writeFile(path, data, size)) return 0;
  auto buf = SoftGL::ImageUtils::readImageRGBA(path);
  if (buf) {
    volatile uint32_t sink = buf->getWidth() * 31u + buf->getHeight();
    const RGBA *p = buf->get(buf->getWidth() - 1, buf->getHeight() - 1);
    if (p) sink += p->r;
    (void) sink;
  }
  return 0;
}
