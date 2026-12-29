part of 'player_controls.dart';

// ---------------------------------------------------------------------------
// Keyboard
// ---------------------------------------------------------------------------

/// Returns the [EditableTextState] owning [FocusManager.primaryFocus], if any.
///
/// Flutter dispatches key events up the focus tree before handing unhandled
/// keys to [WidgetsApp]'s [DefaultTextEditingShortcuts] and the platform
/// text-input / IME pipeline. Ancestor shortcuts must check this and return
/// [KeyEventResult.ignored] while a text field is focused; otherwise keys like
/// Space (including CJK IME candidate confirmation) and arrow navigation are
/// swallowed before reaching the editor or OS IME.
EditableTextState? focusedEditableText() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null || !ctx.mounted) return null;
  if (ctx is StatefulElement && ctx.state is EditableTextState) {
    return ctx.state as EditableTextState;
  }
  return ctx.findAncestorStateOfType<EditableTextState>();
}

/// Media keys for a subtree, backed by [desktopShortcutsProvider].
///
/// Yields Space and arrow-based shortcuts while a text field has focus so the
/// editor and platform IME (Windows / macOS / Linux) receive them untouched.
/// Dedicated hardware media keys remain active even while typing.
class PlayerShortcuts extends ConsumerWidget {
  const PlayerShortcuts({
    super.key,
    required this.child,
    this.autofocus = false,
    this.enableGlobalOverlays = true,
  });

  final Widget child;
  final bool autofocus;
  final bool enableGlobalOverlays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(playerActionsProvider);
    final config = ref.watch(desktopShortcutsProvider);
    void volume(double delta) =>
        actions.setVolume(ref.read(playbackProvider).volume + delta);

    final mediaBindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
          actions.playPause,
      const SingleActivator(LogicalKeyboardKey.mediaTrackNext): actions.next,
      const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious):
          actions.previous,
    };
    final playPauseBinding = config.bindingFor(DesktopShortcutAction.playPause);
    final playPauseActivator = playPauseBinding.toActivator();

    final globalBindings = <ShortcutActivator, VoidCallback>{
      if (enableGlobalOverlays && UiProfile.current.isDesktop) ...{
        config
            .bindingFor(DesktopShortcutAction.commandPalette)
            .toActivator(): () =>
            showCommandPalette(context),
        config
            .bindingFor(DesktopShortcutAction.fullscreenStage)
            .toActivator(): () {
          if (!ref.read(playbackProvider).hasTrack) return;
          final nav = Navigator.maybeOf(context, rootNavigator: true);
          if (nav == null) return;
          var alreadyOpen = false;
          nav.popUntil((route) {
            alreadyOpen = route.settings.name == '/fullscreen-stage';
            return true;
          });
          if (!alreadyOpen) {
            nav.push(FullscreenStagePage.route());
          }
        },
      },
    };

    final navigationBindings = <ShortcutActivator, VoidCallback>{
      config.bindingFor(DesktopShortcutAction.nextTrack).toActivator():
          actions.next,
      config.bindingFor(DesktopShortcutAction.previousTrack).toActivator():
          actions.previous,
      config.bindingFor(DesktopShortcutAction.volumeUp).toActivator(): () =>
          volume(0.05),
      config.bindingFor(DesktopShortcutAction.volumeDown).toActivator(): () =>
          volume(-0.05),
      config.bindingFor(DesktopShortcutAction.seekForward).toActivator(): () =>
          actions.seekRelative(const Duration(seconds: 10)),
      config.bindingFor(DesktopShortcutAction.seekBackward).toActivator(): () =>
          actions.seekRelative(const Duration(seconds: -10)),
      config.bindingFor(DesktopShortcutAction.toggleMute).toActivator():
          actions.toggleMute,
      if (enableGlobalOverlays && UiProfile.current.isDesktop)
        config
            .bindingFor(DesktopShortcutAction.showShortcuts)
            .toActivator(): () =>
            showKeyboardShortcutsDialog(context),
    };

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) {
        final keyboard = HardwareKeyboard.instance;
        for (final entry in mediaBindings.entries) {
          if (entry.key.accepts(event, keyboard)) {
            entry.value();
            return KeyEventResult.handled;
          }
        }
        final editable = focusedEditableText();
        final isTextInput = editable != null && !editable.widget.readOnly;
        for (final entry in globalBindings.entries) {
          if (entry.key.accepts(event, keyboard)) {
            entry.value();
            return KeyEventResult.handled;
          }
        }
        if (!isTextInput && playPauseActivator.accepts(event, keyboard)) {
          actions.playPause();
          return KeyEventResult.handled;
        }
        if (editable != null) return KeyEventResult.ignored;
        for (final entry in navigationBindings.entries) {
          if (entry.key.accepts(event, keyboard)) {
            entry.value();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Focus(autofocus: autofocus, child: child),
    );
  }
}
