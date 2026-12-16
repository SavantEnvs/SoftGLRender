// Known-answer probe for mayhem/test.sh (upstream has no test suite). Built with the
// project's normal flags. Prints what the project's own loaders produce for a file:
//   selftest model <path>   -> counts, bounds and per-mesh material textures (ModelLoader)
//   selftest image <path>   -> size and a pixel checksum (ImageUtils::readImageRGBA)
#include <cstdio>
#include <cstring>
#include <string>

#include "Base/ImageUtils.h"
#include "Base/Logger.h"
#include "Viewer/Config.h"
#include "Viewer/ModelLoader.h"

using namespace SoftGL;
using namespace SoftGL::View;

static void quiet(void *, int, const char *) {}

static void dumpNode(const ModelNode &node, int depth) {
  for (const auto &mesh : node.meshes) {
    printf("mesh depth=%d prims=%zu verts=%zu indices=%zu shading=%d alpha=%d doubleSided=%d\n", depth,
           mesh.primitiveCnt, mesh.vertexes.size(), mesh.indices.size(), (int) mesh.material->shadingModel,
           (int) mesh.material->alphaMode, (int) mesh.material->doubleSided);
    for (int t = 0; t < 16; t++) {
      auto it = mesh.material->textureData.find(t);
      if (it == mesh.material->textureData.end()) continue;
      const auto &td = it->second;
      printf("  tex type=%d size=%zux%zu wrap=%d,%d\n", t, td.width, td.height, (int) td.wrapModeU,
             (int) td.wrapModeV);
    }
  }
  for (const auto &c : node.children) dumpNode(c, depth + 1);
}

int main(int argc, char **argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: %s model|image <path>\n", argv[0]);
    return 2;
  }
  Logger::setLogFunc(nullptr, quiet);
  if (strcmp(argv[1], "image") == 0) {
    auto buf = ImageUtils::readImageRGBA(argv[2]);
    if (!buf) {
      printf("image ok=0\n");
      return 1;
    }
    unsigned long sum = 0;
    for (size_t y = 0; y < buf->getHeight(); y++)
      for (size_t x = 0; x < buf->getWidth(); x++) {
        const RGBA *p = buf->get(x, y);
        sum = sum * 31 + p->r + 3 * p->g + 5 * p->b + 7 * p->a;
        sum &= 0xffffffffUL;
      }
    const RGBA *p0 = buf->get(0, 0);
    printf("image ok=1 size=%zux%zu px0=%d,%d,%d,%d sum=%lu\n", buf->getWidth(), buf->getHeight(), p0->r, p0->g,
           p0->b, p0->a, sum);
    return 0;
  }
  Config config;
  ModelLoader loader(config);
  if (!loader.loadModel(argv[2]) || !loader.getScene().model) {
    printf("model ok=0\n");
    return 1;
  }
  const auto &m = *loader.getScene().model;
  printf("model ok=1 meshes=%zu prims=%zu verts=%zu\n", m.meshCnt, m.primitiveCnt, m.vertexCnt);
  printf("aabb min=%.3f,%.3f,%.3f max=%.3f,%.3f,%.3f\n", m.rootAABB.min.x, m.rootAABB.min.y, m.rootAABB.min.z,
         m.rootAABB.max.x, m.rootAABB.max.y, m.rootAABB.max.z);
  dumpNode(m.rootNode, 0);
  return 0;
}
