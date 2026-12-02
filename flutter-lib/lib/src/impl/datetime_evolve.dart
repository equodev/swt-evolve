import 'utils/test_anchors.dart';
import 'dart:async' show scheduleMicrotask;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/date_time_patterns.dart';
import 'package:intl/intl.dart';
import '../gen/datetime.dart';
import '../gen/event.dart';
import '../gen/swt.dart';
import '../impl/composite_evolve.dart';
import '../theme/theme_extensions/spinner_theme_extension.dart';
import 'key_forwarding.dart';
import 'utils/client_locale.dart';
import 'utils/drop_down_layout.dart';
import 'utils/widget_utils.dart';
import 'utils/timed_layout_builder.dart';

const _kDtButtonWidth = 9.0;
const _kDtIconSize = 9.0;
// A drop-down date's calendar button is as wide as two Win32 scroll bars (2 x SM_CXVSCROLL), as
// Windows 10 and later draw it: an app that lays a Text over the date leaves that much uncovered.
const _kDtCalendarButtonWidth = 34.0;
const _kDtCalendarIconSize = 16.0;

class DateTimeImpl<T extends DateTimeSwt, V extends VDateTime>
    extends CompositeImpl<T, V> {
  int _selectedField = 0;
  bool _isUpHovered = false;
  bool _isDownHovered = false;
  final _focusNode = FocusNode();
  final _fieldKeys = <GlobalKey>[];
  String _digitBuffer = '';
  OverlayEntry? _calendarOverlay;
  bool _calendarDropped = false;

  int _maxDigits(_FieldDef f) => f.max >= 1000 ? 4 : 2;

  // A date or time takes its keys on [_focusNode], so a press anywhere in it (the stepper and the
  // drop-down button too) focuses that node; a CALENDAR keeps the composite's focus.
  bool get _hasFields => !hasStyle(state.style, SWT.CALENDAR);

  @override
  FocusNode? get swtFocusNode => _hasFields ? _focusNode : super.swtFocusNode;

  @override
  void takeFocusOnPress() => _hasFields ? _focusNode.requestFocus() : super.takeFocusOnPress();

  // The calendar popup is an OverlayEntry outside this subtree, so it is rebuilt with the control.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _calendarOverlay?.markNeedsBuild();
  }

  @override
  void initState() {
    super.initState();
    addOpenPopupEscape(_calendarClosesOnKey);
  }

  @override
  void dispose() {
    removeOpenPopupEscape(_calendarClosesOnKey);
    _closeCalendarOverlay();
    _focusNode.dispose();
    super.dispose();
  }

  // Win32 offers the Escape that closes its calendar as a Traverse with doit=false, which closes no
  // dialog around the field, and then as a KeyDown.
  bool _calendarClosesOnKey(KeyEvent event) =>
      mounted && _calendarOverlay != null && event.logicalKey == LogicalKeyboardKey.escape;

  // The editable part of the control -- its ground and its digits -- follows the cell it edits.
  // The spinner buttons and the drop-down trigger deliberately do not: upstream SWT keeps those
  // platform affordances on the platform's own colors.
  Color _ground(BuildContext context, Color fallback) =>
      getBackgroundColor(
        background: state.background,
        defaultColor: fallback,
        context: context,
      ) ??
      fallback;

  Color _ink(BuildContext context, Color fallback) => getForegroundColor(
        foreground: state.foreground,
        defaultColor: fallback,
        context: context,
        minContrast: Theme.of(context).extension<SpinnerThemeExtension>()!.minTextContrast,
      );

  // The palette a CALENDAR-style DateTime paints with: it is a Control in the tree, so it follows
  // the same rule as any other. The drop-down popup does NOT use this: upstream SWT paints that
  // with the platform's own colors, not the cell's.
  ColorScheme _calendarColorScheme(BuildContext context) {
    final base = Theme.of(context).colorScheme;
    final onSurface = _ink(context, base.onSurface);
    return base.copyWith(
      surface: _ground(context, base.surface),
      onSurface: onSurface,
      onSurfaceVariant: onSurface.withOpacity(0.7),
    );
  }

  void _openCalendarOverlay({required ColorScheme colorScheme}) {
    _closeCalendarOverlay();
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    // Measured against the overlay the entry is inserted into, not the view: the app is drawn
    // through a Transform the overlay sits inside, so the two spaces differ once SWT asks for a
    // zoom of its own.
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final offset = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final size = renderBox.size;

    _calendarOverlay = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: _dismissCalendar,
              behavior: HitTestBehavior.translucent,
            ),
          ),
          CustomSingleChildLayout(
            delegate: DropDownLayout(offset & size, shrinkToFit: false),
            // The calendar takes its month's width; the layout only bounds it by the window.
            child: tagSemantics(null, IntrinsicWidth(
                child: Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(4),
                  child: _CalendarWidget(
                    year: _year,
                    month: _month,
                    selectedDay: _day,
                    showWeekNumbers: false,
                    enabled: state.enabled ?? true,
                    colorScheme: colorScheme,
                    onDaySelected: (y, m, d) {
                      setState(() {
                        state.year = y;
                        state.month = m;
                        state.day = d;
                        _calendarDropped = false;
                      });
                      _closeCalendarOverlay();
                      // Picked on the press, with the button held.
                      widget.sendSelectionSelection(state, _makeSelectionEvent()..stateMask = SWT.BUTTON1);
                    },
                    onMonthChanged: (_, __) {},
                  ),
                ),
              ), id: 'calendar:${state.swt}/${state.id}'),
          ),
        ],
      ),
    );
    Overlay.of(context).insert(_calendarOverlay!);
  }

  void _closeCalendarOverlay() {
    _calendarOverlay?.remove();
    _calendarOverlay = null;
  }

  /// Closes the calendar leaving the date as it was.
  void _dismissCalendar() {
    setState(() => _calendarDropped = false);
    _closeCalendarOverlay();
  }

  @override
  Widget build(BuildContext context) {
    final style = state.style;
    if (hasStyle(style, SWT.CALENDAR)) {
      return _buildCalendar(context);
    } else if (hasStyle(style, SWT.TIME)) {
      return _buildTime(context);
    } else {
      return _buildDate(context);
    }
  }

  // ── CALENDAR ──────────────────────────────────────────────────────────────

  Widget _buildCalendar(BuildContext context) {
    final colorScheme = _calendarColorScheme(context);
    final enabled = state.enabled ?? true;
    final showWeekNumbers = hasStyle(state.style, SWT.CALENDAR_WEEKNUMBERS);

    final now = DateTime.now();
    final year = state.year ?? now.year;
    final month = state.month ?? now.month - 1;
    final day = state.day ?? 1;

    return wrap(
      _CalendarWidget(
        year: year,
        month: month,
        selectedDay: day,
        showWeekNumbers: showWeekNumbers,
        enabled: enabled,
        colorScheme: colorScheme,
        onDaySelected: (y, m, d) {
          // Selection reports a change of date, so the day already selected fires none.
          if (y == year && m == month && d == day) return;
          setState(() {
            state.year = y;
            state.month = m;
            state.day = d;
          });
          // A day is selected on its press, with the button held.
          widget.sendSelectionSelection(state, _makeSelectionEvent()..stateMask = SWT.BUTTON1);
        },
        onDayDoubleClicked: () => widget.sendSelectionDefaultSelection(state, null),
        isRepeatPress: () => isRepeatPress,
        answerPress: answerPress,
        onMonthChanged: (y, m) {
          setState(() {
            state.year = y;
            state.month = m;
          });
          widget.sendSelectionSelection(state, _makeSelectionEvent());
        },
      ),
    );
  }

  // ── TIME ──────────────────────────────────────────────────────────────────

  Widget _buildTime(BuildContext context) {
    final theme = Theme.of(context).extension<SpinnerThemeExtension>()!;
    final style = state.style;
    final enabled = state.enabled ?? true;
    final isShort = hasStyle(style, SWT.SHORT);

    final now = DateTime.now();
    final hours = state.hours ?? now.hour;
    final minutes = state.minutes ?? now.minute;
    final seconds = state.seconds ?? now.second;

    final fields = <_FieldDef>[
      _FieldDef(
        value: hours,
        min: 0,
        max: 23,
        format: (v) => v.toString().padLeft(2, '0'),
        onChanged: (v) {
          setState(() => state.hours = v);
          widget.sendSelectionSelection(state, _makeSelectionEvent());
        },
      ),
      _FieldDef(
        value: minutes,
        min: 0,
        max: 59,
        format: (v) => v.toString().padLeft(2, '0'),
        onChanged: (v) {
          setState(() => state.minutes = v);
          widget.sendSelectionSelection(state, _makeSelectionEvent());
        },
      ),
      if (!isShort)
        _FieldDef(
          value: seconds,
          min: 0,
          max: 59,
          format: (v) => v.toString().padLeft(2, '0'),
          onChanged: (v) {
            setState(() => state.seconds = v);
            widget.sendSelectionSelection(state, _makeSelectionEvent());
          },
        ),
    ];

    return wrap(_buildSpinnerContent(theme, enabled, fields, ':'));
  }

  // ── DATE ──────────────────────────────────────────────────────────────────

  Widget _buildDate(BuildContext context) {
    final theme = Theme.of(context).extension<SpinnerThemeExtension>()!;
    final style = state.style;
    final enabled = state.enabled ?? true;
    final isShort = hasStyle(style, SWT.SHORT);
    final hasDropDown = hasStyle(style, SWT.DROP_DOWN);

    final year = _year;
    final month = _month;
    final day = _day;

    final layout = _numericDateLayout(userLocale());
    final byLetter = <String, _FieldDef>{
      'M': _FieldDef(
        value: month + 1,
        min: 1,
        max: 12,
        format: (v) => v.toString().padLeft(2, '0'),
        onChanged: (v) {
          setState(() => state.month = v - 1);
          widget.sendSelectionSelection(state, _makeSelectionEvent());
        },
      ),
      if (!isShort)
        'd': _FieldDef(
          value: day,
          min: 1,
          max: _daysInMonth(year, month),
          format: (v) => v.toString().padLeft(2, '0'),
          onChanged: (v) {
            setState(() => state.day = v);
            widget.sendSelectionSelection(state, _makeSelectionEvent());
          },
        ),
      'y': _FieldDef(
        value: year,
        min: 1752,
        max: 9999,
        format: (v) => v.toString(),
        onChanged: (v) {
          setState(() => state.year = v);
          widget.sendSelectionSelection(state, _makeSelectionEvent());
        },
      ),
    };
    final fields = [for (final letter in layout.order) ?byLetter[letter]];

    // Upstream SWT opens the drop-down calendar in the platform's own colors, not the cell's, even
    // when the field itself follows the table -- so this one keeps the app theme.
    final colorScheme = Theme.of(context).colorScheme;

    return wrap(_buildSpinnerContent(
      theme,
      enabled,
      fields,
      layout.separator,
      calendarButton: hasDropDown
          ? _CalendarButton(
              semanticsId: 'dropdown:${state.swt}/${state.id}',
              enabled: enabled,
              isOpen: _calendarDropped,
              theme: theme,
              onTap: () => _dropCalendar(!_calendarDropped, colorScheme),
            )
          : null,
      dropCalendar: hasDropDown ? (drop) => _dropCalendar(drop, colorScheme) : null,
    ));
  }

  void _dropCalendar(bool drop, ColorScheme colorScheme) {
    if (drop == _calendarDropped) return;
    setState(() => _calendarDropped = drop);
    if (drop) {
      _openCalendarOverlay(colorScheme: colorScheme);
    } else {
      _closeCalendarOverlay();
    }
  }

  // ── Shared spinner content ─────────────────────────────────────────────────

  Widget _buildSpinnerContent(
    SpinnerThemeExtension theme,
    bool enabled,
    List<_FieldDef> fields,
    String separator, {
    Widget? calendarButton,
    ValueChanged<bool>? dropCalendar,
  }) {
    final selIdx = _selectedField.clamp(0, fields.length - 1);
    final background = _ground(
        context, enabled ? theme.backgroundColor : theme.disabledBackgroundColor);
    final textColor =
        enabled ? _ink(context, theme.textColor) : theme.disabledTextColor;
    final iconColor = enabled ? theme.iconColor : theme.disabledIconColor;

    while (_fieldKeys.length < fields.length) {
      _fieldKeys.add(GlobalKey());
    }

    Widget fieldRow() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < fields.length; i++) ...[
          if (i > 0) _FieldSeparator(text: separator, theme: theme),
          ColoredBox(
            key: _fieldKeys[i],
            color: i == selIdx && enabled
                ? theme.focusedBorderColor.withOpacity(0.15)
                : Colors.transparent,
            child: Padding(
              // Less padding on the separator side so numbers sit tight to the separator
              padding: EdgeInsets.only(
                left: i == 0 ? 2 : 0,
                right: i == fields.length - 1 ? 2 : 0,
              ),
              child: Text(
                fields[i].format(fields[i].value),
                style: getTextStyle(
                  context: context,
                  font: state.font,
                  textColor: textColor,
                  baseTextStyle: theme.textStyle,
                ),
              ),
            ),
          ),
        ],
      ],
    );

    Widget spinnerButtons() => SizedBox(
      width: _kDtButtonWidth,
      child: Column(
        children: [
          Expanded(
            child: _ArrowButton(
              icon: Icons.arrow_drop_up,
              iconSize: _kDtIconSize,
              iconColor: _isUpHovered && enabled ? theme.iconHoverColor : iconColor,
              backgroundColor: _isUpHovered && enabled ? theme.buttonHoverColor : theme.buttonBackgroundColor,
              borderColor: theme.borderColor,
              borderWidth: theme.borderWidth,
              showBottomBorder: true,
              enabled: enabled,
              onTap: enabled ? () => _adjust(fields, selIdx, 1) : null,
              onHoverChanged: (h) => setState(() => _isUpHovered = h),
            ),
          ),
          Expanded(
            child: _ArrowButton(
              icon: Icons.arrow_drop_down,
              iconSize: _kDtIconSize,
              iconColor: _isDownHovered && enabled ? theme.iconHoverColor : iconColor,
              backgroundColor: _isDownHovered && enabled ? theme.buttonHoverColor : theme.buttonBackgroundColor,
              borderColor: theme.borderColor,
              borderWidth: theme.borderWidth,
              showBottomBorder: false,
              enabled: enabled,
              onTap: enabled ? () => _adjust(fields, selIdx, -1) : null,
              onHoverChanged: (h) => setState(() => _isDownHovered = h),
            ),
          ),
        ],
      ),
    );

    return Focus(
      focusNode: _focusNode,
      // Java routes the keys it is forwarded to its focus control, so it must know this one has it.
      onFocusChange: (focused) => focused
          ? widget.sendFocusFocusIn(state, null)
          : widget.sendFocusFocusOut(state, null),
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final idx = _selectedField.clamp(0, fields.length - 1);
        final key = event.logicalKey;
        // As on Win32: F4 and Alt+Down open and close a drop-down's calendar, Escape closes it.
        if (dropCalendar != null &&
            (key == LogicalKeyboardKey.f4 ||
                (key == LogicalKeyboardKey.arrowDown && HardwareKeyboard.instance.isAltPressed))) {
          _digitBuffer = '';
          dropCalendar(!_calendarDropped);
          return KeyEventResult.handled;
        }
        if (dropCalendar != null && key == LogicalKeyboardKey.escape && _calendarDropped) {
          dropCalendar(false);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
          _digitBuffer = '';
          dropCalendar?.call(false);
          widget.sendSelectionDefaultSelection(state, null);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _digitBuffer = '';
          _adjust(fields, idx, 1);
          return KeyEventResult.handled;
        } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _digitBuffer = '';
          _adjust(fields, idx, -1);
          return KeyEventResult.handled;
        } else if (event.logicalKey == LogicalKeyboardKey.home ||
            event.logicalKey == LogicalKeyboardKey.end) {
          _digitBuffer = '';
          final f = fields[idx];
          final next = event.logicalKey == LogicalKeyboardKey.home ? f.min : f.max;
          // Selection reports a change of value, so a field already at its limit fires none.
          if (next != f.value) f.onChanged(next);
          return KeyEventResult.handled;
        } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          if (_selectedField > 0) setState(() { _digitBuffer = ''; _selectedField--; });
          return KeyEventResult.handled;
        } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          if (_selectedField < fields.length - 1) setState(() { _digitBuffer = ''; _selectedField++; });
          return KeyEventResult.handled;
        }
        final char = event.character;
        if (char != null && char.length == 1) {
          final digit = int.tryParse(char);
          if (digit != null) {
            final f = fields[idx];
            final maxLen = _maxDigits(f);
            _digitBuffer += char;
            final parsed = int.parse(_digitBuffer);
            final clamped = parsed.clamp(f.min, f.max);
            f.onChanged(clamped);
            final autoAdvance = _digitBuffer.length >= maxLen || parsed * 10 > f.max;
            if (autoAdvance) {
              if (_selectedField < fields.length - 1) {
                setState(() { _digitBuffer = ''; _selectedField++; });
              } else {
                _digitBuffer = '';
              }
            }
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      // The whole control takes the click, as a native date field does; the buttons keep theirs.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          setState(() {
            _digitBuffer = '';
            _selectedField = _fieldNearest(details.globalPosition.dx, fields.length);
          });
        },
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: TimedLayoutBuilder(
            builder: (ctx, constraints) {
              final isBounded = constraints.hasBoundedWidth;
              // The field is drawn over the whole height Java gave it, as Win32 draws its picker, so
              // it lines up with a Text an app lays beside or over it.
              return Container(
                height: constraints.hasBoundedHeight ? constraints.maxHeight : null,
                decoration: BoxDecoration(
                  color: background,
                  border: Border.all(
                    color: enabled ? theme.borderColor : theme.disabledBorderColor,
                    width: theme.borderWidth,
                  ),
                  borderRadius: BorderRadius.circular(theme.borderRadius),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    mainAxisSize: isBounded ? MainAxisSize.max : MainAxisSize.min,
                    children: [
                      if (isBounded)
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: fieldRow(),
                          ),
                        )
                      else
                        fieldRow(),
                      // A drop-down date is set from its calendar, so the button replaces the stepper.
                      calendarButton ?? spinnerButtons(),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// The field whose span is closest to the global [x]; the last one past the end.
  int _fieldNearest(double x, int count) {
    var nearest = 0;
    var best = double.infinity;
    for (int i = 0; i < count; i++) {
      final box = _fieldKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null) continue;
      final left = box.localToGlobal(Offset.zero).dx;
      final right = left + box.size.width;
      final distance = x < left ? left - x : (x > right ? x - right : 0.0);
      if (distance <= best) {
        best = distance;
        nearest = i;
      }
    }
    return nearest;
  }

  void _adjust(List<_FieldDef> fields, int idx, int delta) {
    if (idx < 0 || idx >= fields.length) return;
    final f = fields[idx];
    int next = f.value + delta;
    if (next > f.max) next = f.min;
    if (next < f.min) next = f.max;
    f.onChanged(next);
  }

  int get _year => state.year ?? DateTime.now().year;
  int get _month => state.month ?? DateTime.now().month - 1;
  int get _day => state.day ?? DateTime.now().day;

  int _daysInMonth(int year, int month) => DateTime(year, month + 2, 0).day;

  VEvent _makeSelectionEvent() {
    final now = DateTime.now();
    return VEvent()
      ..x = state.year ?? now.year
      ..y = state.month ?? (now.month - 1)
      ..width = state.day ?? now.day
      ..height = state.hours ?? now.hour
      ..count = state.minutes ?? now.minute
      ..index = state.seconds ?? now.second;
  }
}

// ── Numeric date layout ──────────────────────────────────────────────────

final Map<String, Map<String, String>> _datePatterns = dateTimePatternMap();

/// The order of the day, month and year fields ('d', 'M', 'y') and the separator between them in
/// [locale]'s numeric date. Win32 takes them from the user's short-date format; the user's locale
/// is the browser's on the web and the JVM's on desktop.
({List<String> order, String separator}) _numericDateLayout(Locale locale) {
  final name = Intl.verifiedLocale(locale.toLanguageTag(), _datePatterns.containsKey,
      onFailure: (_) => 'en_US')!;
  final pattern = _datePatterns[name]?['yMd'] ?? 'M/d/y';
  final order = <String>[];
  final separators = <String>[];
  var pending = StringBuffer();
  for (final char in pattern.split('')) {
    if (char == 'd' || char == 'M' || char == 'y') {
      if (order.isEmpty || order.last != char) {
        if (order.isNotEmpty) separators.add(pending.toString());
        order.add(char);
      }
      pending = StringBuffer();
    } else {
      pending.write(char);
    }
  }
  if (order.length != 3 || separators.isEmpty || separators.first.isEmpty) {
    return (order: const ['M', 'd', 'y'], separator: '/');
  }
  return (order: order, separator: separators.first);
}

// ── Calendar names ───────────────────────────────────────────────────────

// Process-wide and constant: the locale data DateFormat reads ships with intl, and loading it is
// synchronous.
bool _dateFormattingLoaded = false;

/// The month header, the weekday labels and the first day of the week a calendar shows in a
/// locale, as Win32's does.
class _CalendarNames {
  final DateFormat _monthAndYear;

  /// The first day of the week, as a [DateTime.weekday].
  final int firstWeekday;

  /// The weekday labels, starting with [firstWeekday].
  final List<String> weekdays;

  _CalendarNames._(this._monthAndYear, this.firstWeekday, this.weekdays);

  factory _CalendarNames.of(Locale locale) {
    if (!_dateFormattingLoaded) {
      initializeDateFormatting();
      _dateFormattingLoaded = true;
    }
    final name = Intl.verifiedLocale(locale.toLanguageTag(), DateFormat.localeExists,
        onFailure: (_) => 'en_US')!;
    final format = DateFormat.yMMMM(name);
    final symbols = format.dateSymbols;
    // intl counts the first day from Monday = 0 and its weekday names from Sunday = 0.
    final first = symbols.FIRSTDAYOFWEEK + 1;
    // intl has no CLDR short width, which English's two-letter names are.
    final labels = name.split('_').first == 'en'
        ? const ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa']
        : [
            for (final label in symbols.STANDALONESHORTWEEKDAYS)
              label.endsWith('.') ? label.substring(0, label.length - 1) : label
          ];
    return _CalendarNames._(
        format, first, [for (var i = 0; i < 7; i++) labels[(first + i) % 7]]);
  }

  String monthAndYear(DateTime month) => _monthAndYear.format(month);
}

// ── Field definition ──────────────────────────────────────────────────────

class _FieldDef {
  final int value;
  final int min;
  final int max;
  final String Function(int) format;
  final ValueChanged<int> onChanged;

  const _FieldDef({
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onChanged,
  });
}

// ── Arrow button ───────────────────────────────────────────────────────────

class _ArrowButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final Color iconColor;
  final Color backgroundColor;
  final Color borderColor;
  final double borderWidth;
  final bool showBottomBorder;
  final bool enabled;
  final VoidCallback? onTap;
  final ValueChanged<bool> onHoverChanged;

  const _ArrowButton({
    required this.icon,
    required this.iconSize,
    required this.iconColor,
    required this.backgroundColor,
    required this.borderColor,
    required this.borderWidth,
    required this.showBottomBorder,
    required this.enabled,
    this.onTap,
    required this.onHoverChanged,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => onHoverChanged(true),
      onExit: (_) => onHoverChanged(false),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: backgroundColor,
            border: Border(
              left: BorderSide(color: borderColor, width: borderWidth),
              bottom: showBottomBorder
                  ? BorderSide(color: borderColor, width: borderWidth * 0.5)
                  : BorderSide.none,
            ),
          ),
          child: Center(
            child: Icon(icon, size: iconSize, color: iconColor),
          ),
        ),
      ),
    );
  }
}

// ── Field separator ────────────────────────────────────────────────────────

class _FieldSeparator extends StatelessWidget {
  final String text;
  final SpinnerThemeExtension theme;

  const _FieldSeparator({required this.text, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: (theme.textStyle ?? const TextStyle()).copyWith(
        color: theme.textColor,
      ),
    );
  }
}

// ── Calendar button ────────────────────────────────────────────────────────

class _CalendarButton extends StatefulWidget {
  final String semanticsId;
  final bool enabled;
  final bool isOpen;
  final SpinnerThemeExtension theme;
  final VoidCallback onTap;

  const _CalendarButton({
    required this.semanticsId,
    required this.enabled,
    required this.isOpen,
    required this.theme,
    required this.onTap,
  });

  @override
  State<_CalendarButton> createState() => _CalendarButtonState();
}

class _CalendarButtonState extends State<_CalendarButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return tagSemantics(null, MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: Container(
          width: _kDtCalendarButtonWidth,
          decoration: BoxDecoration(
            color: _isHovered && widget.enabled
                ? t.buttonHoverColor
                : t.buttonBackgroundColor,
            border: Border(
              left: BorderSide(color: t.borderColor, width: t.borderWidth),
            ),
          ),
          child: Center(
            child: Icon(
              widget.isOpen ? Icons.arrow_drop_up : Icons.arrow_drop_down,
              size: _kDtCalendarIconSize,
              color: widget.enabled ? t.iconColor : t.disabledIconColor,
            ),
          ),
        ),
      ),
    ), id: widget.semanticsId);
  }
}

// ── Calendar widget ────────────────────────────────────────────────────────

class _CalendarWidget extends StatefulWidget {
  final int year;
  final int month;
  final int selectedDay;
  final bool showWeekNumbers;
  final bool enabled;
  final ColorScheme colorScheme;
  final void Function(int year, int month, int day) onDaySelected;
  final VoidCallback? onDayDoubleClicked;
  final bool Function()? isRepeatPress;
  /// [ControlImpl.answerPress] of the DateTime the calendar is part of; a drop-down's calendar has none.
  final void Function(VoidCallback answer)? answerPress;
  final void Function(int year, int month) onMonthChanged;

  const _CalendarWidget({
    required this.year,
    required this.month,
    required this.selectedDay,
    required this.showWeekNumbers,
    required this.enabled,
    required this.colorScheme,
    required this.onDaySelected,
    this.onDayDoubleClicked,
    this.isRepeatPress,
    this.answerPress,
    required this.onMonthChanged,
  });

  @override
  State<_CalendarWidget> createState() => _CalendarWidgetState();
}

class _CalendarWidgetState extends State<_CalendarWidget> {
  late int _displayYear;
  late int _displayMonth;
  bool _secondPress = false;

  @override
  void initState() {
    super.initState();
    _displayYear = widget.year;
    _displayMonth = widget.month;
  }

  @override
  void didUpdateWidget(_CalendarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.year != widget.year ||
        oldWidget.month != widget.month ||
        oldWidget.selectedDay != widget.selectedDay) {
      _displayYear = widget.year;
      _displayMonth = widget.month;
    }
  }

  void _prevMonth() {
    setState(() {
      if (_displayMonth == 0) {
        _displayMonth = 11;
        _displayYear--;
      } else {
        _displayMonth--;
      }
    });
    widget.onMonthChanged(_displayYear, _displayMonth);
  }

  void _nextMonth() {
    setState(() {
      if (_displayMonth == 11) {
        _displayMonth = 0;
        _displayYear++;
      } else {
        _displayMonth++;
      }
    });
    widget.onMonthChanged(_displayYear, _displayMonth);
  }

  // As on Win32 and GTK, a calendar selects the day on the press. On a CALENDAR a second press on that
  // day within the double-click time selects nothing new, and its release is the DefaultSelection.
  void _pressDay(int day) {
    // After the press has reached the control, whose MouseDown comes first and counts its clicks.
    void answer() {
      // The control counts the clicks of its own pointer, so its double click is the native one.
      _secondPress = widget.onDayDoubleClicked != null && (widget.isRepeatPress?.call() ?? false);
      if (!_secondPress) widget.onDaySelected(_displayYear, _displayMonth, day);
    }

    final answerPress = widget.answerPress;
    if (answerPress != null) {
      answerPress(answer);
    } else {
      scheduleMicrotask(answer);
    }
  }

  void _releaseDay() {
    if (!_secondPress) return;
    _secondPress = false;
    widget.onDayDoubleClicked!();
  }

  int _isoWeekNumber(DateTime date) {
    final thursday = date.add(Duration(days: 4 - (date.weekday % 7 == 0 ? 7 : date.weekday)));
    final jan1 = DateTime(thursday.year, 1, 1);
    return ((thursday.difference(jan1).inDays) / 7).floor() + 1;
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.colorScheme;
    final names = _CalendarNames.of(systemLocale());
    final firstDay = DateTime(_displayYear, _displayMonth + 1, 1);
    final startOffset = (firstDay.weekday - names.firstWeekday) % 7;
    final daysInMonth = DateTime(_displayYear, _displayMonth + 2, 0).day;
    final totalCells = startOffset + daysInMonth;
    final rows = (totalCells / 7).ceil();

    const cellSize = 28.0;
    const weekNumWidth = 28.0;

    return Container(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: prev / Month Year / next
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left, size: 18),
                onPressed: widget.enabled ? _prevMonth : null,
                splashRadius: 16,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
              // A locale's longer header shrinks rather than overflow a narrow calendar.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    names.monthAndYear(firstDay),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: cs.onSurface,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right, size: 18),
                onPressed: widget.enabled ? _nextMonth : null,
                splashRadius: 16,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Day-of-week labels
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.showWeekNumbers)
                SizedBox(
                  width: weekNumWidth,
                  child: Text(
                    'Wk',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              for (final label in names.weekdays)
                SizedBox(
                  width: cellSize,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          // Day grid
          for (int row = 0; row < rows; row++)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.showWeekNumbers) ...[
                  Builder(builder: (context) {
                    final firstCellIndex = row * 7;
                    final dayNum = firstCellIndex - startOffset + 1;
                    final clampedDay = dayNum.clamp(1, daysInMonth);
                    final date = DateTime(_displayYear, _displayMonth + 1, clampedDay);
                    return SizedBox(
                      width: weekNumWidth,
                      height: cellSize,
                      child: Center(
                        child: Text(
                          '${_isoWeekNumber(date)}',
                          style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                        ),
                      ),
                    );
                  }),
                ],
                for (int col = 0; col < 7; col++) ...[
                  Builder(builder: (context) {
                    final cellIndex = row * 7 + col;
                    final dayNum = cellIndex - startOffset + 1;
                    final isValid = dayNum >= 1 && dayNum <= daysInMonth;
                    final isSelected = isValid &&
                        dayNum == widget.selectedDay &&
                        _displayYear == widget.year &&
                        _displayMonth == widget.month;
                    final isToday = isValid &&
                        dayNum == DateTime.now().day &&
                        _displayMonth == DateTime.now().month - 1 &&
                        _displayYear == DateTime.now().year;

                    return _DayCell(
                      day: isValid ? dayNum : null,
                      isSelected: isSelected,
                      isToday: isToday,
                      enabled: widget.enabled && isValid,
                      cellSize: cellSize,
                      colorScheme: cs,
                      onPress: isValid && widget.enabled ? () => _pressDay(dayNum) : null,
                      onRelease: isValid && widget.enabled && widget.onDayDoubleClicked != null
                          ? _releaseDay
                          : null,
                    );
                  }),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

// ── Day cell ───────────────────────────────────────────────────────────────

class _DayCell extends StatefulWidget {
  final int? day;
  final bool isSelected;
  final bool isToday;
  final bool enabled;
  final double cellSize;
  final ColorScheme colorScheme;
  final VoidCallback? onPress;
  final VoidCallback? onRelease;

  const _DayCell({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.enabled,
    required this.cellSize,
    required this.colorScheme,
    this.onPress,
    this.onRelease,
  });

  @override
  State<_DayCell> createState() => _DayCellState();
}

class _DayCellState extends State<_DayCell> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    if (widget.day == null) {
      return SizedBox(width: widget.cellSize, height: widget.cellSize);
    }

    final cs = widget.colorScheme;
    Color bgColor;
    Color textColor;

    if (widget.isSelected) {
      bgColor = cs.primary;
      textColor = cs.onPrimary;
    } else if (_isHovered && widget.enabled) {
      bgColor = cs.primaryContainer;
      textColor = cs.onPrimaryContainer;
    } else {
      bgColor = Colors.transparent;
      textColor = widget.isToday
          ? cs.primary
          : widget.enabled
              ? cs.onSurface
              : cs.onSurface.withAlpha(97);
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      // The press itself, not a tap down: a tap is only decided on the release when the press and the
      // release arrive together, after the control has sent its MouseUp.
      child: Listener(
        onPointerDown: widget.onPress == null
            ? null
            : (e) {
                if (e.buttons == kPrimaryButton) widget.onPress!();
              },
        child: GestureDetector(
          onTapUp: widget.onRelease == null ? null : (_) => widget.onRelease!(),
          child: Container(
            width: widget.cellSize,
            height: widget.cellSize,
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
              border: widget.isToday && !widget.isSelected
                  ? Border.all(color: cs.primary, width: 1)
                  : null,
            ),
            child: Center(
              child: Text(
                '${widget.day}',
                style: TextStyle(
                  fontSize: 12,
                  color: textColor,
                  fontWeight: widget.isToday ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}