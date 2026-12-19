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

/// Covers the whole app until the phone owner unlocks it: on start, and
/// again after the app spent more than [lockAfter] in the background.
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
  UnlockResult? _last;
  DateTime? _backgroundSince;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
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
          setState(() {
            _locked = true;
            _last = null;
          });
          _unlock();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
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
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Hidden from screen readers and taps while locked.
        ExcludeSemantics(
          excluding: _locked,
          child: AbsorbPointer(absorbing: _locked, child: widget.child),
        ),
        if (_locked)
          _LockScreen(
            asking: _asking,
            last: _last,
            onUnlock: _unlock,
            onContinueWithoutLock: _continueWithoutLock,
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
                if (!noLock)
                  FilledButton.icon(
                    key: const ValueKey('app-unlock'),
                    onPressed: asking ? null : onUnlock,
                    icon: const Icon(Icons.lock_open),
                    label: const Text('Desbloquear'),
                  )
                else
                  OutlinedButton(
                    key: const ValueKey('app-continue-without-lock'),
                    onPressed: onContinueWithoutLock,
                    child: const Text('Continuar mesmo assim'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
