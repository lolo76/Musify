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

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart'
    show closeCurrentBottomSheet;
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/widgets/mini_player.dart';

class BottomNavigationPage extends StatefulWidget {
  const BottomNavigationPage({required this.child, super.key});

  final StatefulNavigationShell child;

  @override
  State<BottomNavigationPage> createState() => _BottomNavigationPageState();
}

class _BottomNavigationPageState extends State<BottomNavigationPage> {
  late final _miniPlayerVisibilityStream = audioHandler.mediaItem
      .map((mediaItem) => mediaItem != null)
      .distinct();

  bool? _previousOfflineMode;

  /// Track the previously selected shell branch to detect reselects.
  int? _previousShellIndex;

  // Apple TV: each branch Navigator has its own focus scope, so the remote's
  // arrow keys can never leave the page for the navigation rail or the mini
  // player. These scopes let an arrow pressed at an edge jump between them:
  // page ←→ rail, rail ↓ mini player, mini player ↑ page / ← rail.
  final _railScope = FocusScopeNode(debugLabel: 'NavigationRail');
  final _pageScope = FocusScopeNode(debugLabel: 'ShellPage');
  final _miniPlayerScope = FocusScopeNode(debugLabel: 'MiniPlayer');
  final _miniPlayerKey = GlobalKey();
  StreamSubscription<bool>? _miniPlayerShownSubscription;

  @override
  void initState() {
    super.initState();
    if (isTvosPlatform) {
      // The mini player appearing can cover the item that just started it.
      _miniPlayerShownSubscription = _miniPlayerVisibilityStream
          .where((visible) => visible)
          // Wait for the mini player's grow animation to settle first.
          .listen(
            (_) => Future.delayed(
              const Duration(milliseconds: 350),
              _revealAboveMiniPlayer,
            ),
          );
    }
  }

  @override
  void dispose() {
    _miniPlayerShownSubscription?.cancel();
    _railScope.dispose();
    _pageScope.dispose();
    _miniPlayerScope.dispose();
    super.dispose();
  }

  /// Focusable nodes of [scope] in reading order, skipping nodes nested in
  /// another focusable one: traversal descendants list children first, so
  /// without this the mini player's play button would win over the row.
  List<FocusNode> _outerFocusables(FocusScopeNode scope) {
    final nodes = scope.traversalDescendants
        .where((node) => node.canRequestFocus)
        .toList();
    final outer = nodes
        .where((node) => !node.ancestors.any(nodes.contains))
        .toList()
      ..sort((a, b) {
        final dy = a.rect.top.compareTo(b.rect.top);
        return dy != 0 ? dy : a.rect.left.compareTo(b.rect.left);
      });
    return outer;
  }

  /// Focuses [scope]'s last focused child, else its [index]-th focusable.
  void _focusIn(FocusScopeNode scope, [int index = 0]) {
    if (scope.focusedChild != null) {
      scope.requestFocus();
      return;
    }
    final nodes = _outerFocusables(scope);
    if (nodes.isEmpty) {
      scope.requestFocus();
      return;
    }
    nodes[index.clamp(0, nodes.length - 1)].requestFocus();
  }

  void _focusRail(int selectedIndex) {
    final destinations = _outerFocusables(_railScope);
    if (destinations.isEmpty) return;
    destinations[selectedIndex.clamp(0, destinations.length - 1)]
        .requestFocus();
  }

  void _focusMiniPlayer() {
    if (audioHandler.mediaItem.value == null) return;
    _focusIn(_miniPlayerScope);
  }

  /// The mini player floats over the page, but scrolling a newly focused item
  /// into view only keeps it inside the viewport, which runs under the mini
  /// player. Scroll further so the item stays visible above it.
  void _revealAboveMiniPlayer() {
    // After the frame: focus changes are applied asynchronously.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final focus = primaryFocus;
      final focusContext = focus?.context;
      final miniPlayer = _miniPlayerKey.currentContext?.findRenderObject();
      if (focus == null ||
          focusContext == null ||
          miniPlayer is! RenderBox ||
          !miniPlayer.hasSize ||
          audioHandler.mediaItem.value == null) {
        return;
      }
      // In the mini player's own coordinates, so the tvOS scaling cancels out.
      final overlap = miniPlayer.globalToLocal(focus.rect.bottomLeft).dy + 8;
      if (overlap <= 0) return;
      // Skip shrink-wrapped inner lists (nothing to scroll) and use the first
      // vertical ancestor that can actually move, e.g. the page's scroll view.
      var scrollable = Scrollable.maybeOf(focusContext, axis: Axis.vertical);
      while (scrollable != null &&
          scrollable.position.maxScrollExtent <=
              scrollable.position.minScrollExtent) {
        scrollable = Scrollable.maybeOf(
          scrollable.context,
          axis: Axis.vertical,
        );
      }
      final position = scrollable?.position;
      if (position == null) return;
      position.animateTo(
        (position.pixels + overlap).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    });
  }

  Widget _tvEdgeFocus({
    required Map<TraversalDirection, VoidCallback> edges,
    required Widget child,
    VoidCallback? onMoved,
  }) {
    if (!isTvosPlatform) return child;
    return Actions(
      actions: {
        DirectionalFocusIntent: _EdgeDirectionalFocusAction(edges, onMoved),
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.child.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;

        final currentIndex = widget.child.currentIndex;
        if (currentIndex != 0) {
          widget.child.goBranch(0);
        } else {
          SystemNavigator.pop();
        }
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: offlineMode,
        builder: (context, isOfflineMode, _) {
          if (_previousOfflineMode != null &&
              _previousOfflineMode != isOfflineMode) {
            SchedulerBinding.instance.addPostFrameCallback((_) {
              _handleOfflineModeChange(isOfflineMode);
            });
          }
          _previousOfflineMode = isOfflineMode;

          return LayoutBuilder(
            builder: (context, constraints) {
              final isLargeScreen = MediaQuery.of(context).size.width >= 600;
              final items = _getNavigationItems(isOfflineMode);

              return Scaffold(
                body: SafeArea(
                  child: Row(
                    children: [
                      if (isLargeScreen)
                        _tvEdgeFocus(
                          edges: {
                            TraversalDirection.right: () =>
                                _focusIn(_pageScope),
                            TraversalDirection.down: _focusMiniPlayer,
                          },
                          child: FocusScope(
                            node: _railScope,
                            child: NavigationRail(
                              labelType: NavigationRailLabelType.selected,
                              destinations: items
                                  .map(
                                    (item) => NavigationRailDestination(
                                      icon: Icon(item.icon),
                                      selectedIcon: Icon(item.selectedIcon),
                                      label: Text(item.label),
                                    ),
                                  )
                                  .toList(),
                              selectedIndex: _getCurrentIndex(
                                items,
                                isOfflineMode,
                              ),
                              onDestinationSelected: (index) =>
                                  _onTabTapped(index, items),
                            ),
                          ),
                        ),
                      Expanded(
                        child: _tvEdgeFocus(
                          edges: {
                            TraversalDirection.left: () => _focusRail(
                              _getCurrentIndex(items, isOfflineMode),
                            ),
                            TraversalDirection.down: _focusMiniPlayer,
                          },
                          onMoved: _revealAboveMiniPlayer,
                          child: StreamBuilder<bool>(
                            initialData: audioHandler.mediaItem.value != null,
                            stream: _miniPlayerVisibilityStream,
                            builder: (context, snapshot) {
                              final mediaQuery = MediaQuery.of(context);
                              final isMiniPlayerVisible =
                                  snapshot.data ?? false;
                              final bottomPadding = !isMiniPlayerVisible
                                  ? mediaQuery.padding.bottom
                                  : mediaQuery.padding.bottom +
                                        miniPlayerTotalHeight;

                              return Stack(
                                alignment: Alignment.bottomCenter,
                                children: [
                                  MediaQuery(
                                    data: mediaQuery.copyWith(
                                      padding: mediaQuery.padding.copyWith(
                                        bottom: bottomPadding,
                                      ),
                                    ),
                                    child: FocusScope(
                                      node: _pageScope,
                                      child: widget.child,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    child: _tvEdgeFocus(
                                      edges: {
                                        TraversalDirection.left: () =>
                                            _focusRail(
                                              _getCurrentIndex(
                                                items,
                                                isOfflineMode,
                                              ),
                                            ),
                                        TraversalDirection.up: () =>
                                            _focusIn(_pageScope),
                                      },
                                      child: FocusScope(
                                        key: _miniPlayerKey,
                                        node: _miniPlayerScope,
                                        child: const MiniPlayer(),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                bottomNavigationBar: !isLargeScreen
                    ? NavigationBar(
                        selectedIndex: _getCurrentIndex(items, isOfflineMode),
                        labelBehavior: languageSetting == const Locale('en', '')
                            ? NavigationDestinationLabelBehavior
                                  .onlyShowSelected
                            : NavigationDestinationLabelBehavior.alwaysHide,
                        onDestinationSelected: (index) =>
                            _onTabTapped(index, items),
                        destinations: items
                            .map(
                              (item) => NavigationDestination(
                                icon: Icon(item.icon),
                                selectedIcon: Icon(item.selectedIcon),
                                label: item.label,
                              ),
                            )
                            .toList(),
                      )
                    : null,
              );
            },
          );
        },
      ),
    );
  }

  List<_NavigationItem> _getNavigationItems(bool isOfflineMode) {
    final items = <_NavigationItem>[
      _NavigationItem(
        icon: FluentIcons.home_24_regular,
        selectedIcon: FluentIcons.home_24_filled,
        label: context.l10n?.home ?? 'Home',
        shellIndex: 0,
      ),
    ];

    // Only add search tab in online mode
    if (!isOfflineMode) {
      items.add(
        _NavigationItem(
          icon: FluentIcons.search_24_regular,
          selectedIcon: FluentIcons.search_24_filled,
          label: context.l10n?.search ?? 'Search',
          shellIndex: 1,
        ),
      );
    }

    items.addAll([
      _NavigationItem(
        icon: FluentIcons.book_24_regular,
        selectedIcon: FluentIcons.book_24_filled,
        label: context.l10n?.library ?? 'Library',
        shellIndex: 2,
      ),
      _NavigationItem(
        icon: FluentIcons.settings_24_regular,
        selectedIcon: FluentIcons.settings_24_filled,
        label: context.l10n?.settings ?? 'Settings',
        shellIndex: 3,
      ),
    ]);

    return items;
  }

  void _handleOfflineModeChange(bool isOfflineMode) {
    if (!mounted) return;

    final currentRoute = GoRouterState.of(context).matchedLocation;

    // If we're switching to offline mode and currently on search tab
    if (isOfflineMode && currentRoute.startsWith('/search')) {
      // Navigate to home
      widget.child.goBranch(0);
    }
  }

  void _onTabTapped(int index, List<_NavigationItem> items) {
    if (index < items.length) {
      final item = items[index];
      final isReselect = _previousShellIndex == item.shellIndex;

      // Close any open bottom sheet before switching tabs
      closeCurrentBottomSheet();

      // If user taps the same tab again, reset it to initial state.
      // Otherwise, preserve the branch state.
      if (isReselect) {
        widget.child.goBranch(item.shellIndex, initialLocation: true);
      } else {
        widget.child.goBranch(item.shellIndex);
      }

      _previousShellIndex = item.shellIndex;
    }
  }

  int _getCurrentIndex(List<_NavigationItem> items, bool isOfflineMode) {
    final currentShellIndex = widget.child.currentIndex;

    if (items.isEmpty) return 0;

    // Try to find the current shell index in the available items
    final matchedIndex = items.indexWhere(
      (item) => item.shellIndex == currentShellIndex,
    );
    if (matchedIndex != -1) return matchedIndex;

    // If the Search branch (1) is active but Search is hidden in offline mode,
    // fall back to the Home tab.
    if (isOfflineMode && currentShellIndex == 1) return 0;

    // Final fallback: return the first tab to keep UI in a valid state.
    return 0;
  }
}

class _NavigationItem {
  const _NavigationItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.shellIndex,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int shellIndex;
}

/// Moves focus like the default arrow-key action, and runs the [edges]
/// callback for the pressed direction when nothing lies that way inside the
/// current focus scope.
class _EdgeDirectionalFocusAction extends Action<DirectionalFocusIntent> {
  _EdgeDirectionalFocusAction(this.edges, [this.onMoved]);

  final Map<TraversalDirection, VoidCallback> edges;
  final VoidCallback? onMoved;

  @override
  void invoke(DirectionalFocusIntent intent) {
    final focus = primaryFocus;
    if (focus == null) return;
    if (intent.ignoreTextFields && focus.context?.widget is EditableText) {
      return;
    }
    final moved = focus.focusInDirection(intent.direction);
    if (moved) {
      onMoved?.call();
    } else {
      edges[intent.direction]?.call();
    }
  }
}
