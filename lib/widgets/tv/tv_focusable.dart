/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Makes a touch-only widget reachable with the Apple TV remote.
///
/// On tvOS the Siri Remote moves focus with arrow-key events and sends
/// Enter/Select to activate, but a bare [GestureDetector] never takes focus.
/// This wrapper gives [child] a focus node, runs [onTap] on Select, and draws
/// the usual tvOS focus treatment (slight zoom and an accent outline).
///
/// On every other platform it returns [child] unchanged, so existing touch
/// behaviour and layout are untouched.
class TvFocusable extends StatefulWidget {
  const TvFocusable({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.scale = 1.06,
    this.autofocus = false,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Bound to the remote's Play/Pause button when focused, the usual tvOS
  /// substitute for a long press.
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final double scale;
  final bool autofocus;

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    if (!isTvosPlatform || widget.onTap == null) return widget.child;

    final colorScheme = Theme.of(context).colorScheme;

    return FocusableActionDetector(
      autofocus: widget.autofocus,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      shortcuts: {
        if (widget.onLongPress != null)
          const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
              const _LongPressIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
        _LongPressIntent: CallbackAction<_LongPressIntent>(
          onInvoke: (_) {
            widget.onLongPress?.call();
            return null;
          },
        ),
      },
      child: AnimatedScale(
        scale: _focused ? widget.scale : 1,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          foregroundDecoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            border: Border.all(
              color: _focused ? colorScheme.primary : Colors.transparent,
              width: 3,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _LongPressIntent extends Intent {
  const _LongPressIntent();
}

/// Lays the app out for a television on Apple TV.
///
/// tvOS reports a 1920×1080 point screen, which Flutter treats as 1920×1080
/// logical pixels: the phone-sized UI would look tiny from the sofa. This
/// renders the app on a smaller logical canvas ([scale] times smaller) that is
/// then scaled up to fill the screen, the same way Android TV uses a 2× density
/// for 1080p. Text, icons and touch targets grow together and stay sharp.
///
/// It also adds the TV safe-area margins Apple recommends (60 pt top/bottom,
/// 80 pt left/right) so nothing is cut off by overscan.
class TvScaffoldScaler extends StatelessWidget {
  const TvScaffoldScaler({required this.child, this.scale = 1.5, super.key});

  final Widget child;
  final double scale;

  @override
  Widget build(BuildContext context) {
    if (!isTvosPlatform) return child;

    final mediaQuery = MediaQuery.of(context);
    final size = mediaQuery.size;
    final logicalSize = Size(size.width / scale, size.height / scale);
    const overscan = EdgeInsets.symmetric(horizontal: 80, vertical: 60);

    return FittedBox(
      fit: BoxFit.fill,
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: logicalSize,
        child: MediaQuery(
          data: mediaQuery.copyWith(
            size: logicalSize,
            devicePixelRatio: mediaQuery.devicePixelRatio * scale,
            padding: overscan / scale,
            viewPadding: overscan / scale,
            // Remote navigation is a keyboard-like input: always show focus.
            navigationMode: NavigationMode.directional,
          ),
          child: child,
        ),
      ),
    );
  }
}
