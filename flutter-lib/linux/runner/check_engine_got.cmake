# Fails the build when the Flutter engine no longer imports a symbol the runner patches in its GOT
# (engine_got.cc). At run time a missing symbol only logs a g_warning and frames silently present the
# slow way, so a Flutter upgrade that drops one has to stop here.
#
#   cmake -DOBJDUMP=<objdump> -DENGINE=<libflutter_linux_gtk.so> -P check_engine_got.cmake
#
# gdk_gl_context_clear_current is left out: engines from Flutter 3.50 no longer clear the context
# after drawing, and opaque_present.cc patches it only where it is still imported.
set(REQUIRED_SYMBOLS
  gdk_cairo_draw_from_gl      # opaque_present.cc
  gdk_gl_context_make_current # opaque_present.cc
  epoxy_glTexImage2D          # opaque_present.cc
  epoxy_glReadPixels          # shared_frame.cc
  gtk_widget_queue_draw       # draw_on_arrival.cc
)

if(NOT OBJDUMP)
  message(FATAL_ERROR "No objdump to read ${ENGINE}'s relocations with: install binutils")
endif()
execute_process(COMMAND "${OBJDUMP}" -R "${ENGINE}"
  OUTPUT_VARIABLE relocations ERROR_VARIABLE error RESULT_VARIABLE result)
if(NOT result EQUAL 0)
  message(FATAL_ERROR "${OBJDUMP} -R ${ENGINE} failed: ${error}")
endif()

set(missing "")
foreach(symbol IN LISTS REQUIRED_SYMBOLS)
  if(NOT relocations MATCHES "[ \t]${symbol}([@ \t\r\n]|$)")
    list(APPEND missing ${symbol})
  endif()
endforeach()
if(missing)
  message(FATAL_ERROR "${ENGINE} no longer imports ${missing}: the runner's GOT patches for them "
    "would do nothing. Update the patches in runner/ to the engine's new calls.")
endif()
