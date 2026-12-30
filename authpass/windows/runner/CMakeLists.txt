cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "passkey_channel.cpp"
  "passkey_provider.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "window_placement.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# The portable version, built with --dart-define=AUTHPASS_PORTABLE=true. Flutter
# passes this on in base64.
file(READ "${FLUTTER_MANAGED_DIR}/ephemeral/generated_config.cmake" FLUTTER_CONFIG)
string(FIND "${FLUTTER_CONFIG}" "QVVUSFBBU1NfUE9SVEFCTEU9dHJ1ZQ==" PORTABLE_AT)
if(NOT PORTABLE_AT EQUAL -1)
  target_compile_definitions(${BINARY_NAME} PRIVATE "AUTHPASS_PORTABLE")
endif()

# AUTHPASS_STANDALONE=true. Keep the two COM identities independent even
# when the Store and installer versions run at the same time.
string(FIND "${FLUTTER_CONFIG}" "QVVUSFBBU1NfU1RBTkRBTE9ORT10cnVl" STANDALONE_AT)
if(NOT STANDALONE_AT EQUAL -1)
  target_compile_definitions(${BINARY_NAME} PRIVATE "AUTHPASS_STANDALONE")
endif()

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE bcrypt ncrypt)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
