# GLCanvas contexts without the Flutter bridge, for the web backend: the server renders each canvas
# off-screen and the client paints the frames. Same sources as the desktop bridge's GL contexts.
cmake_minimum_required(VERSION 3.13)
project(equo_gl LANGUAGES CXX)

find_package(JNI REQUIRED)

add_library(equo_gl SHARED "${CMAKE_CURRENT_SOURCE_DIR}/../runner/gl_context.cc")
target_include_directories(equo_gl PRIVATE ${JNI_INCLUDE_DIRS} "${CMAKE_CURRENT_SOURCE_DIR}/../runner")
target_compile_definitions(equo_gl PRIVATE FLUTTER_LIBRARY_EXPORTS)
target_compile_features(equo_gl PRIVATE cxx_std_17)
set_target_properties(equo_gl PROPERTIES CXX_VISIBILITY_PRESET hidden)
# libX11 and libGL are opened at run time (gl_context.cc), so the library loads where they are missing.
target_link_libraries(equo_gl PRIVATE ${CMAKE_DL_LIBS})
