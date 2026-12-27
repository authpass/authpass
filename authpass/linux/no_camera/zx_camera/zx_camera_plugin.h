// Takes the place of the zx_camera plugin, see no_camera.cmake.

#ifndef AUTHPASS_NO_CAMERA_ZX_CAMERA_PLUGIN_H_
#define AUTHPASS_NO_CAMERA_ZX_CAMERA_PLUGIN_H_

#include <flutter_linux/flutter_linux.h>

static inline void zx_camera_plugin_register_with_registrar(
    FlPluginRegistrar*) {}

#endif  // AUTHPASS_NO_CAMERA_ZX_CAMERA_PLUGIN_H_
