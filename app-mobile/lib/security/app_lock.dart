import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

/// Result of asking the phone owner to prove who they are.
enum UnlockResult {
  unlocked,

  /// Cancelled or failed: stay locked and offer to try again.
  failed,

  /// The phone has no screen lock (PIN, pattern, password or fingerprint).
  noScreenLock,

  /// Too many attempts; the phone asks to wait.
  lockedOut,
}

abstract interface class DeviceAuthenticator {
  Future<UnlockResult> unlock();
}

/// Uses the phone's own lock: fingerprint/face when available, otherwise the
/// same PIN, pattern or password that unlocks the phone.
class LocalDeviceAuthenticator implements DeviceAuthenticator {
  LocalDeviceAuthenticator({LocalAuthentication? auth})
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<UnlockResult> unlock() async {
    try {
      if (!await _auth.isDeviceSupported()) return UnlockResult.noScreenLock;
      final ok = await _auth.authenticate(
        localizedReason: 'Desbloqueie para ver os relatórios',
        persistAcrossBackgrounding: true,
      );
      return ok ? UnlockResult.unlocked : UnlockResult.failed;
    } on LocalAuthException catch (error) {
      return switch (error.code) {
        LocalAuthExceptionCode.noCredentialsSet => UnlockResult.noScreenLock,
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => UnlockResult.lockedOut,
        _ => UnlockResult.failed,
      };
    } catch (_) {
      return UnlockResult.failed;
    }
  }
}

/// Locks the app until the phone owner unlocks it: on start, and again
/// after the app spent more than [lockAfter] in the background.
///
/// Place it ABOVE [MaterialApp] (so it sees the system Back button before
/// the app's Navigator does) and put [AppLockOverlay] in
/// `MaterialApp.builder` to draw the lock screen over every route.
/// The app below stays alive, so a report being filled in is not lost.
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.authenticator,
    required this.child,
    this.lockAfter = const Duration(minutes: 2),
    this.clock = DateTime.now,
  });

  final DeviceAuthenticator authenticator;
  final Widget child;
  final Duration lockAfter;
  final DateTime Function() clock;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _locked = true;
  bool _asking = false;
  bool _covered = false;
  UnlockResult? _last;
  DateTime? _backgroundSince;

  @override
  void initState() {
    super.initState();
    // Added before MaterialApp's own observer, so Back is seen here first.
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// While locked, Back must not pop routes or leave the report form.
  @override
  Future<bool> didPopRoute() async => _locked;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
        // Cover the content before the system takes its snapshot and before
        // the next resume, so the report never flashes on screen.
        if (!_locked && !_asking && !_covered) setState(() => _covered = true);
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        // The unlock prompt itself sends the app to the background briefly.
        if (!_asking) _backgroundSince ??= widget.clock();
      case AppLifecycleState.resumed:
        final since = _backgroundSince;
        _backgroundSince = null;
        if (!_locked &&
            since != null &&
            widget.clock().difference(since) > widget.lockAfter) {
          _lock();
          _unlock();
        } else if (_locked && _last == UnlockResult.noScreenLock) {
          // The owner may have just set a screen lock in the settings.
          _unlock();
        }
        if (_covered) setState(() => _covered = false);
      case AppLifecycleState.detached:
        break;
    }
  }

  void _lock() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _locked = true;
      _last = null;
    });
  }

  Future<void> _unlock() async {
    if (_asking || !_locked) return;
    setState(() => _asking = true);
    final result = await widget.authenticator.unlock();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _last = result;
      if (result == UnlockResult.unlocked) _locked = false;
    });
  }

  void _continueWithoutLock() => setState(() => _locked = false);

  @override
  Widget build(BuildContext context) => _AppLockScope(
    locked: _locked,
    covered: _covered,
    asking: _asking,
    last: _last,
    onUnlock: _unlock,
    onContinueWithoutLock: _continueWithoutLock,
    child: widget.child,
  );
}

class _AppLockScope extends InheritedWidget {
  const _AppLockScope({
    required this.locked,
    required this.covered,
    required this.asking,
    required this.last,
    required this.onUnlock,
    required this.onContinueWithoutLock,
    required super.child,
  });

  final bool locked;
  final bool covered;
  final bool asking;
  final UnlockResult? last;
  final VoidCallback onUnlock;
  final VoidCallback onContinueWithoutLock;

  @override
  bool updateShouldNotify(_AppLockScope old) =>
      locked != old.locked ||
      covered != old.covered ||
      asking != old.asking ||
      last != old.last;
}

/// Draws the lock screen (or a blank cover while the app is leaving the
/// screen) over the app. Use it in `MaterialApp.builder` under an
/// [AppLockGate]; without a gate it shows the app as is.
class AppLockOverlay extends StatelessWidget {
  const AppLockOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_AppLockScope>();
    if (scope == null) return child;
    final hidden = scope.locked || scope.covered;
    return Stack(
      fit: StackFit.expand,
      children: [
        // No taps, keys, focus or screen reader while hidden.
        ExcludeFocus(
          excluding: hidden,
          child: ExcludeSemantics(
            excluding: hidden,
            child: AbsorbPointer(absorbing: hidden, child: child),
          ),
        ),
        if (scope.locked)
          _LockScreen(
            asking: scope.asking,
            last: scope.last,
            onUnlock: scope.onUnlock,
            onContinueWithoutLock: scope.onContinueWithoutLock,
          )
        else if (scope.covered)
          ColoredBox(
            key: const ValueKey('app-privacy-cover'),
            color: Theme.of(context).colorScheme.surface,
          ),
      ],
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({
    required this.asking,
    required this.last,
    required this.onUnlock,
    required this.onContinueWithoutLock,
  });

  final bool asking;
  final UnlockResult? last;
  final VoidCallback onUnlock;
  final VoidCallback onContinueWithoutLock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final noLock = last == UnlockResult.noScreenLock;
    final message = switch (last) {
      UnlockResult.noScreenLock =>
        'Este aparelho não tem bloqueio de tela. Qualquer pessoa com o '
            'celular na mão consegue abrir os relatórios. Configure um PIN, '
            'padrão, senha ou digital nas configurações do Android.',
      UnlockResult.lockedOut =>
        'Muitas tentativas. Espere um pouco e tente de novo.',
      UnlockResult.failed => 'Não desbloqueado. Tente de novo.',
      _ =>
        'Os relatórios estão protegidos. Use a digital ou o PIN do '
            'aparelho para abrir.',
    };
    return Material(
      key: const ValueKey('app-lock-screen'),
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/images/brasao_gs.png', height: 120),
                const SizedBox(height: 24),
                Text('Suçuarana Relatórios', style: theme.textTheme.titleLarge),
                const SizedBox(height: 12),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 24),
                FilledButton.icon(
                  key: const ValueKey('app-unlock'),
                  onPressed: asking ? null : onUnlock,
                  icon: const Icon(Icons.lock_open),
                  label: Text(noLock ? 'Tentar de novo' : 'Desbloquear'),
                ),
                if (noLock) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: const ValueKey('app-continue-without-lock'),
                    onPressed: onContinueWithoutLock,
                    child: const Text('Continuar mesmo assim'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
