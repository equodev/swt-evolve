import 'dart:ffi';

/// Asks the host to start the next frame at once and present it as soon as it is drawn, instead
/// of at the display's next frame start: what a pointer move changed then reaches the screen at
/// the next refresh, as on a native toolkit. A one-shot request. False where the host does not take
/// it (a test, a platform whose host does not export it): frames keep their usual schedule.
bool askPromptFrame() {
  final ask = _ask;
  if (ask == null) return false;
  ask();
  return true;
}

final void Function()? _ask = _lookup();

void Function()? _lookup() {
  try {
    return DynamicLibrary.process().lookupFunction<Void Function(), void Function()>('evolve_prompt_frame');
  } catch (_) {
    return null;
  }
}
