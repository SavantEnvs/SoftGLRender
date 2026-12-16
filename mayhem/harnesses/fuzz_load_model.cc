// Fuzz SoftGLRender's model loading: SoftGL::View::ModelLoader::loadModel(path), the
// viewer's entry point for a user-chosen model file. It runs the vendored assimp importer
// (chosen by the file extension, FUZZ_EXT) and then the project's own scene conversion:
// processNode/processMesh/processMaterial (texture map modes, upstream fix 46c140ba03),
// preloadTextureFiles (stb_image through ImageUtils::readImageRGBA) and adjustModelCenter.
#include <cstddef>
#include <cstdint>
#include <string>

#include "Viewer/Config.h"
#include "Viewer/ModelLoader.h"
#include "fuzz_common.h"

#ifndef FUZZ_EXT
#error "define FUZZ_EXT, e.g. -DFUZZ_EXT=\".gltf\""
#endif

static std::string gDir;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
  gDir = softgl_fuzz::makeScratchDir();
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  if (gDir.empty()) gDir = softgl_fuzz::makeScratchDir();
  const std::string path = gDir + "/in" FUZZ_EXT;
  if (!softgl_fuzz::writeFile(path, data, size)) return 0;

  // ModelLoader caches models and textures by path, so a fresh one per input keeps each
  // input's result independent of the previous ones.
  SoftGL::View::Config config;
  SoftGL::View::ModelLoader loader(config);
  if (loader.loadModel(path)) {
    auto &scene = loader.getScene();
    volatile size_t sink = loader.getModelPrimitiveCnt();
    if (scene.model) sink += scene.model->vertexCnt + scene.model->meshCnt;
    (void) sink;
  }
  return 0;
}
