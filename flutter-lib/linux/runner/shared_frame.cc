// Vulkan allocates exportable GPU memory on the card both GL contexts are on; the engine's EGL context copies each frame
// into it and the window's GLX context draws from it, so that no frame goes through CPU memory. Anything missing, or two
// different cards, and frames are read back and uploaded as before.
#include "shared_frame.h"

#include <dlfcn.h>
#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <gdk/gdk.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <atomic>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

#include "vulkan_external.h"

#include "engine_got.h"
#include "engine_vsync.h"

namespace {

constexpr int kSlots = 3;
constexpr int kStableFrames = 3;  // memory is made for a size only once the size has settled

struct Slot {
  int fd = -1;
  VkDeviceSize size = 0;
  bool dedicated = false;
  GLuint raster = 0, window = 0;
};
// Memory being made on a thread of its own: opening Vulkan can take seconds, as it wakes every graphics card.
struct Job {
  std::atomic<int> state{0};  // 0 under way, 1 made, 2 not possible
  Slot slots[kSlots];
  ~Job() { for (Slot &s : slots) if (s.fd >= 0) close(s.fd); }
};
std::mutex g_vulkan_lock;

struct Entry {
  std::shared_ptr<Job> job;
  int width = 0, height = 0, seen = 0, latest = -1;
  bool made = false, imported = false, failed = false;
  Slot slots[kSlots];
  GObject *window = nullptr;  // the GDK window the window textures are for
  EGLContext engine = EGL_NO_CONTEXT;  // the engine context the raster textures are in
  bool dead = false;          // its window is gone
  std::vector<GLuint> old;  // the window's textures of earlier sizes, for its own context to delete
};
std::mutex g_lock;
std::map<const void *, Entry> g_entries;  // by the engine's pixel buffer, one per view
GLubyte g_window_card[16] = {};
bool g_window_known = false;

struct Vk {
  VkInstance instance = VK_NULL_HANDLE;
  VkPhysicalDevice physical = VK_NULL_HANDLE;
  VkDevice device = VK_NULL_HANDLE;
  PFN_vkGetInstanceProcAddr gipa = nullptr;
  PFN_vkGetDeviceProcAddr gdpa = nullptr;
} g_vk;

template <typename T> T I(const char *name) { return reinterpret_cast<T>(g_vk.gipa(g_vk.instance, name)); }
template <typename T> T D(const char *name) { return reinterpret_cast<T>(g_vk.gdpa(g_vk.device, name)); }

// One Vulkan device, the one whose UUID is the GL card's.
bool VulkanReady(const GLubyte *card) {
  static int state = -1;
  if (state >= 0) return state == 1;
  state = 0;
  void *lib = dlopen("libvulkan.so.1", RTLD_NOW);
  if (lib == nullptr) return false;
  g_vk.gipa = reinterpret_cast<PFN_vkGetInstanceProcAddr>(dlsym(lib, "vkGetInstanceProcAddr"));
  VkApplicationInfo app = {VK_STRUCTURE_TYPE_APPLICATION_INFO, nullptr, nullptr, 0, nullptr, 0, VK_API_VERSION_1_1};
  VkInstanceCreateInfo info = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, nullptr, 0, &app, 0, nullptr, 0, nullptr};
  if (I<PFN_vkCreateInstance>("vkCreateInstance")(&info, nullptr, &g_vk.instance) != VK_SUCCESS) return false;
  uint32_t n = 0;
  auto list = I<PFN_vkEnumeratePhysicalDevices>("vkEnumeratePhysicalDevices");
  list(g_vk.instance, &n, nullptr);
  std::vector<VkPhysicalDevice> all(n);
  list(g_vk.instance, &n, all.data());
  for (VkPhysicalDevice p : all) {
    VkPhysicalDeviceIDProperties id = {};
    id.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ID_PROPERTIES;
    VkPhysicalDeviceProperties2 props = {};
    props.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
    props.pNext = &id;
    I<PFN_vkGetPhysicalDeviceProperties2>("vkGetPhysicalDeviceProperties2")(p, &props);
    if (memcmp(id.deviceUUID, card, 16) != 0) continue;
    float priority = 1;
    VkDeviceQueueCreateInfo queue = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, nullptr, 0, 0, 1, &priority};
    const char *wanted[] = {"VK_KHR_external_memory_fd"};
    VkDeviceCreateInfo dev = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, nullptr, 0, 1, &queue, 0, nullptr, 1, wanted, nullptr};
    if (I<PFN_vkCreateDevice>("vkCreateDevice")(p, &dev, nullptr, &g_vk.device) != VK_SUCCESS) return false;
    g_vk.physical = p;
    g_vk.gdpa = I<PFN_vkGetDeviceProcAddr>("vkGetDeviceProcAddr");
    state = 1;
    return true;
  }
  g_debug("Evolve: no Vulkan device is the card OpenGL uses; frames are copied through memory");
  return false;
}

bool Allocate(Slot *slot, int width, int height) {
  VkExternalMemoryImageCreateInfo ext = {VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_IMAGE_CREATE_INFO, nullptr,
                                         VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT};
  VkImageCreateInfo info = {};
  info.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
  info.pNext = &ext;
  info.imageType = VK_IMAGE_TYPE_2D;
  info.format = VK_FORMAT_R8G8B8A8_UNORM;
  info.extent = {static_cast<uint32_t>(width), static_cast<uint32_t>(height), 1};
  info.mipLevels = info.arrayLayers = 1;
  info.samples = VK_SAMPLE_COUNT_1_BIT;
  info.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT |
               VK_IMAGE_USAGE_TRANSFER_DST_BIT;
  VkImage image;
  if (D<PFN_vkCreateImage>("vkCreateImage")(g_vk.device, &info, nullptr, &image) != VK_SUCCESS) return false;
  VkMemoryDedicatedRequirements ded = {};
  ded.sType = VK_STRUCTURE_TYPE_MEMORY_DEDICATED_REQUIREMENTS;
  VkMemoryRequirements2 needs = {};
  needs.sType = VK_STRUCTURE_TYPE_MEMORY_REQUIREMENTS_2;
  needs.pNext = &ded;
  VkImageMemoryRequirementsInfo2 asked = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_REQUIREMENTS_INFO_2, nullptr, image};
  D<PFN_vkGetImageMemoryRequirements2>("vkGetImageMemoryRequirements2")(g_vk.device, &asked, &needs);
  VkPhysicalDeviceMemoryProperties memory = {};
  I<PFN_vkGetPhysicalDeviceMemoryProperties>("vkGetPhysicalDeviceMemoryProperties")(g_vk.physical, &memory);
  uint32_t type = UINT32_MAX;
  for (uint32_t i = 0; i < memory.memoryTypeCount && type == UINT32_MAX; i++) {
    if ((needs.memoryRequirements.memoryTypeBits >> i & 1) &&
        (memory.memoryTypes[i].propertyFlags & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)) type = i;
  }
  if (type == UINT32_MAX) return false;
  slot->dedicated = ded.prefersDedicatedAllocation || ded.requiresDedicatedAllocation;
  VkMemoryDedicatedAllocateInfo only = {VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO, nullptr, image, VK_NULL_HANDLE};
  VkExportMemoryAllocateInfo exp = {VK_STRUCTURE_TYPE_EXPORT_MEMORY_ALLOCATE_INFO, slot->dedicated ? &only : nullptr,
                                    VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT};
  slot->size = needs.memoryRequirements.size;
  VkMemoryAllocateInfo alloc = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, &exp, slot->size, type};
  VkDeviceMemory mem;
  if (D<PFN_vkAllocateMemory>("vkAllocateMemory")(g_vk.device, &alloc, nullptr, &mem) != VK_SUCCESS) return false;
  D<PFN_vkBindImageMemory>("vkBindImageMemory")(g_vk.device, image, mem, 0);
  VkMemoryGetFdInfoKHR get = {VK_STRUCTURE_TYPE_MEMORY_GET_FD_INFO_KHR, nullptr, mem, VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT};
  bool ok = D<PFN_vkGetMemoryFdKHR>("vkGetMemoryFdKHR")(g_vk.device, &get, &slot->fd) == VK_SUCCESS;
  // GL holds the memory through the fd; this side only made it.
  D<PFN_vkDestroyImage>("vkDestroyImage")(g_vk.device, image, nullptr);
  D<PFN_vkFreeMemory>("vkFreeMemory")(g_vk.device, mem, nullptr);
  return ok;
}

// |slot|'s memory as a texture of the current context.
GLuint Import(const Slot &slot, int width, int height) {
  while (glGetError() != GL_NO_ERROR) {}
  GLint saved = 0;
  glGetIntegerv(GL_TEXTURE_BINDING_2D, &saved);
  GLuint memory = 0, texture = 0;
  glCreateMemoryObjectsEXT(1, &memory);
  if (slot.dedicated) {
    GLint yes = 1;
    glMemoryObjectParameterivEXT(memory, GL_DEDICATED_MEMORY_OBJECT_EXT, &yes);
  }
  glImportMemoryFdEXT(memory, slot.size, GL_HANDLE_TYPE_OPAQUE_FD_EXT, dup(slot.fd));
  glGenTextures(1, &texture);
  glBindTexture(GL_TEXTURE_2D, texture);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_TILING_EXT, GL_OPTIMAL_TILING_EXT);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  glTexStorageMem2DEXT(GL_TEXTURE_2D, 1, GL_RGBA8, width, height, memory, 0);
  glBindTexture(GL_TEXTURE_2D, saved);
  GLenum error = glGetError();
  if (error == GL_NO_ERROR) {
    // The texture keeps the memory.
    glDeleteMemoryObjectsEXT(1, &memory);
    return texture;
  }
  g_debug("Evolve: importing a frame's memory failed: 0x%x", error);
  glDeleteTextures(1, &texture);
  glDeleteMemoryObjectsEXT(1, &memory);
  return 0;
}

bool Card(GLubyte *card) {
  if (!epoxy_has_gl_extension("GL_EXT_memory_object_fd")) return false;
  glGetUnsignedBytei_vEXT(GL_DEVICE_UUID_EXT, 0, card);
  return true;
}

// One context per engine, sharing its objects, to release them from the thread the process exits on: NVIDIA's driver
// crashes in its own exit handler when a texture on imported memory is still alive.
struct ExitContext {
  EGLDisplay display;
  EGLContext engine, context;
};
std::vector<ExitContext> g_exit;

void ReleaseAtExit() {
  std::lock_guard<std::mutex> vulkan(g_vulkan_lock);  // a job under way ends first
  std::lock_guard<std::mutex> guard(g_lock);
  eglBindAPI(EGL_OPENGL_ES_API);
  for (const ExitContext &x : g_exit) {
    if (!eglMakeCurrent(x.display, EGL_NO_SURFACE, EGL_NO_SURFACE, x.context)) continue;
    for (auto &pair : g_entries) {
      if (pair.second.engine != x.engine) continue;
      pair.second.failed = true;
      for (Slot &s : pair.second.slots) {
        if (s.raster == 0) continue;
        glDeleteTextures(1, &s.raster);
        s.raster = 0;
      }
    }
    glFinish();
    eglMakeCurrent(x.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
  }
}

void AtExitOnce() {
  static std::once_flag once;
  std::call_once(once, [] { atexit(ReleaseAtExit); });
}

// Whether the engine context current now can be released from at exit; without that nothing is shared.
bool PrepareExit() {
  EGLContext engine = eglGetCurrentContext();
  for (const ExitContext &x : g_exit) if (x.engine == engine) return true;
  EGLDisplay display = eglGetCurrentDisplay();
  EGLint id = 0, count = 0;
  EGLConfig config = nullptr;
  eglQueryContext(display, engine, EGL_CONFIG_ID, &id);
  const EGLint which[] = {EGL_CONFIG_ID, id, EGL_NONE};
  eglChooseConfig(display, which, &config, 1, &count);
  const EGLint attribs[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
  EGLContext context = eglCreateContext(display, config, engine, attribs);
  if (context == EGL_NO_CONTEXT) return false;
  AtExitOnce();
  g_exit.push_back({display, engine, context});
  return true;
}

void OnWindowGone(gpointer, GObject *window) {
  std::lock_guard<std::mutex> guard(g_lock);
  for (auto &pair : g_entries) {
    if (pair.second.window != window) continue;
    pair.second.window = nullptr;
    pair.second.dead = true;
  }
}

// The engine thread's part of letting go of |e|, in the context it was made in.
void FreeRaster(Entry *e) {
  for (Slot &s : e->slots) {
    if (s.fd >= 0) close(s.fd);
    if (s.raster != 0) glDeleteTextures(1, &s.raster);
    s.fd = -1;
    s.raster = 0;
  }
}

// Starts making the memory of |e|, whose context is current. False when it cannot be shared.
bool Start(Entry *e) {
  std::vector<GLubyte> card(16);
  if (!Card(card.data())) return false;
  if (memcmp(card.data(), g_window_card, 16) != 0) {
    g_debug("Evolve: Flutter and the window are on different graphics cards; frames are copied through memory");
    return false;
  }
  const auto *renderer = reinterpret_cast<const char *>(glGetString(GL_RENDERER));
  if (renderer == nullptr || strstr(renderer, "llvmpipe") != nullptr) return false;
  if (!PrepareExit()) return false;
  e->engine = eglGetCurrentContext();
  auto job = std::make_shared<Job>();
  e->job = job;
  int width = e->width, height = e->height;
  std::thread([job, card, width, height] {
    std::lock_guard<std::mutex> guard(g_vulkan_lock);
    bool made = VulkanReady(card.data());
    for (Slot &s : job->slots) made = made && Allocate(&s, width, height);
    job->state = made ? 1 : 2;
  }).detach();
  return true;
}

// Takes the memory the job made into the engine's context.
bool Finish(Entry *e) {
  for (int i = 0; i < kSlots; i++) {
    e->slots[i] = e->job->slots[i];
    e->job->slots[i].fd = -1;
  }
  e->job.reset();
  for (Slot &s : e->slots) if ((s.raster = Import(s, e->width, e->height)) == 0) return false;
  return true;
}

// Waits for the copy just issued without staying inside the driver: some drivers hold a lock through glFinish that every
// other thread drawing in the process then waits for.
void WaitForCopy() {
  if (epoxy_gl_version() < 30) {
    glFinish();
    return;
  }
  GLsync fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
  if (fence == nullptr) {
    glFinish();
    return;
  }
  GLenum state = glClientWaitSync(fence, GL_SYNC_FLUSH_COMMANDS_BIT, 0);
  while (state == GL_TIMEOUT_EXPIRED) {
    usleep(100);
    state = glClientWaitSync(fence, 0, 0);
  }
  glDeleteSync(fence);
}

typedef void (*ReadPixelsFn)(GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, void *);
ReadPixelsFn *g_epoxy_read_pixels = nullptr;

// The engine's glReadPixels of a whole frame, left out when the window has the frame in GPU memory.
void EngineReadPixels(GLint x, GLint y, GLsizei width, GLsizei height, GLenum format, GLenum type, void *pixels) {
  if (pixels != nullptr && x == 0 && y == 0 && format == GL_RGBA && type == GL_UNSIGNED_BYTE && width >= 64 &&
      height >= 64 && SharedFrameCopy(width, height, pixels)) {
    return;
  }
  (*g_epoxy_read_pixels)(x, y, width, height, format, type, pixels);
}
ReadPixelsFn g_engine_read_pixels = EngineReadPixels;

}  // namespace

bool SharedFrameInstall() {
  g_epoxy_read_pixels = reinterpret_cast<ReadPixelsFn *>(dlsym(RTLD_DEFAULT, "epoxy_glReadPixels"));
  return g_epoxy_read_pixels != nullptr &&
         EngineGotPatch("epoxy_glReadPixels", reinterpret_cast<void *>(&g_engine_read_pixels)) != 0;
}

bool SharedFrameCopy(int width, int height, const void *pixels) {
  std::unique_lock<std::mutex> guard(g_lock);
  for (auto it = g_entries.begin(); it != g_entries.end();) {
    if (it->second.dead && it->second.engine == eglGetCurrentContext()) {
      FreeRaster(&it->second);
      it = g_entries.erase(it);
    } else {
      ++it;
    }
  }
  Entry &e = g_entries[pixels];
  if (e.width != width || e.height != height) {
    Entry fresh;
    fresh.old = e.old;
    for (Slot &s : e.slots) if (s.window != 0) fresh.old.push_back(s.window);
    fresh.window = e.window;
    FreeRaster(&e);
    e = fresh;
    e.width = width;
    e.height = height;
  }
  if (e.failed || !g_window_known || ++e.seen < kStableFrames) return false;
  if (!e.made) {
    if (e.job == nullptr) {
      e.failed = !Start(&e);
      return false;
    }
    int state = e.job->state;
    if (state == 0) return false;
    e.failed = state == 2 || !Finish(&e);
    if (e.failed) return false;
    e.made = true;
  }
  int next = (e.latest + 1) % kSlots;
  GLint saved = 0;
  glGetIntegerv(GL_TEXTURE_BINDING_2D, &saved);
  glBindTexture(GL_TEXTURE_2D, e.slots[next].raster);
  glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, width, height);
  glBindTexture(GL_TEXTURE_2D, saved);
  // The GTK thread takes the same lock. Only this thread removes |e|.
  guard.unlock();
  WaitForCopy();
  guard.lock();
  if (e.failed) return false;
  e.latest = next;
  return e.imported;
}

unsigned SharedFrameTexture(const void *pixels, int width, int height) {
  std::lock_guard<std::mutex> guard(g_lock);
  if (!g_window_known) g_window_known = Card(g_window_card);
  auto it = g_entries.find(pixels);
  if (it == g_entries.end()) return 0;
  Entry &e = it->second;
  GdkGLContext *context = gdk_gl_context_get_current();
  GObject *window = context != nullptr ? G_OBJECT(gdk_gl_context_get_window(context)) : nullptr;
  if (window == nullptr) return 0;
  // Another window's view with the same buffer, or the first: the textures are of the context of the window before.
  if (e.window != window) {
    bool watched = false;
    for (auto &pair : g_entries) watched |= pair.second.window == window;
    if (!watched) g_object_weak_ref(window, OnWindowGone, nullptr);
    e.window = window;
    e.dead = false;
    e.old.clear();
    for (Slot &s : e.slots) s.window = 0;
    e.imported = false;
  }
  if (!e.old.empty()) {
    glDeleteTextures(static_cast<GLsizei>(e.old.size()), e.old.data());
    e.old.clear();
  }
  if (e.failed || e.latest < 0 || e.width != width || e.height != height) return 0;
  if (!e.imported) {
    for (Slot &s : e.slots) {
      if ((s.window = Import(s, width, height)) == 0) {
        e.failed = true;
        g_warning("Evolve: the window cannot use frames in GPU memory; they are copied through memory");
        EngineScheduleFrames();  // this one may not have been read back
        return 0;
      }
    }
    e.imported = true;
    g_debug("Evolve: %dx%d frames are shared in GPU memory", width, height);
  }
  return e.slots[e.latest].window;
}
