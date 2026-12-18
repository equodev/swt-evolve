cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Find Java
find_package(Java REQUIRED)
find_package(JNI REQUIRED)

set(FLUTTER_LIBRARY_NAME "flutter_bridge")
# generated_plugin_registrant.cc is intentionally not compiled in: its
# fl_register_plugins() would make the bridge require webview_all at load time. The
# bridge registers it lazily via dlopen instead (EquoRegisterPlugins in flutter_bridge.cc).
add_library(${FLUTTER_LIBRARY_NAME} SHARED
  "flutter_bridge.cc"
  "draw_on_arrival.cc"
  "engine_got.cc"
  "engine_vsync.cc"
  "gl_context.cc"
  "motion_on_arrival.cc"
  "opaque_present.cc"
  "shared_frame.cc"
  "system_cursor.cc"
  "gl_present_hook.cc"
  "glx_visual.cc"
  "egl_device.cc"
)
# gl_context.cc, gl_present_hook.cc and glx_visual.cc dlopen libGL and libX11, so the bridge loads where they are missing.
# egl_device.cc's libepoxy symbols resolve through GTK on purpose: no new NEEDED entry.
target_link_libraries(${FLUTTER_LIBRARY_NAME} PRIVATE ${CMAKE_DL_LIBS})

# Add JNI include directories
target_include_directories(${FLUTTER_LIBRARY_NAME} PRIVATE 
  ${JNI_INCLUDE_DIRS}
)

# Add compiler definitions for DLL export
target_compile_definitions(${FLUTTER_LIBRARY_NAME} PUBLIC
    FLUTTER_LIBRARY_EXPORTS)

# Configure Flutter dependencies
apply_standard_settings(${FLUTTER_LIBRARY_NAME})
set_target_properties(${FLUTTER_LIBRARY_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_features(${FLUTTER_LIBRARY_NAME} PUBLIC cxx_std_17)

# Link Flutter Linux and required libraries
target_link_libraries(${FLUTTER_LIBRARY_NAME} PRIVATE
  flutter 
)

# Interface with JNI to avoid linking unneeded libs
target_link_libraries(${FLUTTER_LIBRARY_NAME} INTERFACE
  ${JNI_LIBRARIES}
)

# Include required directories
target_include_directories(${FLUTTER_LIBRARY_NAME} PUBLIC
#  "${CMAKE_CURRENT_SOURCE_DIR}"
  "${CMAKE_SOURCE_DIR}"
)

# Add dependencies
add_dependencies(${FLUTTER_LIBRARY_NAME} flutter_assemble)

# The engine must still import every symbol the bridge patches in its GOT (check_engine_got.cmake).
add_custom_command(TARGET ${FLUTTER_LIBRARY_NAME} POST_BUILD
  COMMAND ${CMAKE_COMMAND} "-DOBJDUMP=${CMAKE_OBJDUMP}" "-DENGINE=${FLUTTER_LIBRARY}"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/check_engine_got.cmake"
  VERBATIM)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})
target_compile_features(${BINARY_NAME} PUBLIC cxx_std_17)

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
