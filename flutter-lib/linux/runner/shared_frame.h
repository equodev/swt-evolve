#ifndef RUNNER_SHARED_FRAME_H_
#define RUNNER_SHARED_FRAME_H_
// Hands Flutter's frames to the window in GPU memory when both render on the same graphics card.
// Points the engine's frame readback here. False when the engine does not import it.
bool SharedFrameInstall();
// Raster thread, the frame bound for reading. True when the readback can be left out.
bool SharedFrameCopy(int width, int height, const void *pixels);
// GTK thread, the window's context current: the texture holding the newest frame, or 0.
unsigned SharedFrameTexture(const void *pixels, int width, int height);
#endif
