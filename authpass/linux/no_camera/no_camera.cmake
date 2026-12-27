# Includes the plugins of Flutter, without the camera. AuthPass doesn't scan on
# the desktop, but links every plugin, and wouldn't start without the libraries
# of each: libjpeg.so.8 of Ubuntu, which Debian and Fedora don't have, and a
# newer libstdc++ than the one of Red Hat 9.

set(NO_CAMERA_PLUGINS "${CMAKE_CURRENT_SOURCE_DIR}/flutter/generated_plugins.cmake")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${NO_CAMERA_PLUGINS}")
file(READ "${NO_CAMERA_PLUGINS}" NO_CAMERA_ALL)
string(REGEX REPLACE " +zx_camera[\r\n]+" "" NO_CAMERA_OTHERS "${NO_CAMERA_ALL}")
if(NO_CAMERA_OTHERS STREQUAL NO_CAMERA_ALL)
  message(FATAL_ERROR "zx_camera is not in ${NO_CAMERA_PLUGINS}. "
    "Remove no_camera if AuthPass no longer uses it.")
endif()
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/generated_plugins.cmake" "${NO_CAMERA_OTHERS}")
include("${CMAKE_CURRENT_BINARY_DIR}/generated_plugins.cmake")

target_include_directories(${BINARY_NAME} PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/no_camera")
