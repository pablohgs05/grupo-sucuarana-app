import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/security/app_lock.dart';

class _FakeAuth implements DeviceAuthenticator {
  _FakeAuth(this.results);
  final List<UnlockResult> results;
  int calls = 0;
  @override
  Future<UnlockResult> unlock() async {
    calls++;
    return results.isEmpty ? UnlockResult.unlocked : results.removeAt(0);
  }
}

Widget _app(DeviceAuthenticator auth, {DateTime Function()? clock}) =>
    AppLockGate(
      authenticator: auth,
      clock: clock ?? DateTime.now,
      child: MaterialApp(
        builder: (context, child) => AppLockOverlay(child: child!),
        home: const _Home(),
      ),
    );

class _Home extends StatelessWidget {
  const _Home();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(
          children: [
            const Text('RELATORIO-SIGILOSO'),
            ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('FORMULARIO')),
                ),
              ),
              child: const Text('abrir'),
            ),
          ],
        ),
      );
}

void main() {
  testWidgets('pede desbloqueio ao abrir e libera quando dá certo',
      (tester) async {
    final auth = _FakeAuth([UnlockResult.unlocked]);
    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();

    expect(auth.calls, 1);
    expect(find.byKey(const ValueKey('app-lock-screen')), findsNothing);
    expect(find.text('RELATORIO-SIGILOSO'), findsOneWidget);
  });

  testWidgets('cancelado continua trancado e deixa tentar de novo',
      (tester) async {
    final auth = _FakeAuth([UnlockResult.failed, UnlockResult.unlocked]);
    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app-lock-screen')), findsOneWidget);
    expect(find.text('Não desbloqueado. Tente de novo.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('app-unlock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-lock-screen')), findsNothing);
  });

  testWidgets('aparelho sem bloqueio avisa e deixa continuar',
      (tester) async {
    final auth = _FakeAuth([UnlockResult.noScreenLock]);
    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();

    expect(find.textContaining('não tem bloqueio de tela'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-continue-without-lock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-lock-screen')), findsNothing);
  });

  testWidgets('tranca de novo só depois de 2 minutos em segundo plano',
      (tester) async {
    var now = DateTime(2026, 12, 19, 10);
    final auth = _FakeAuth([
      UnlockResult.unlocked,
      UnlockResult.failed,
    ]);
    await tester.pumpWidget(_app(auth, clock: () => now));
    await tester.pumpAndSettle();
    expect(auth.calls, 1);

    // Short trip (e.g. the camera): stays open.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(const Duration(seconds: 90));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(auth.calls, 1);
    expect(find.byKey(const ValueKey('app-lock-screen')), findsNothing);

    // Long absence: locks again and asks.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 5));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(auth.calls, 2);
    expect(find.byKey(const ValueKey('app-lock-screen')), findsOneWidget);
  });

  testWidgets('o conteúdo por baixo continua vivo (rascunho não se perde)',
      (tester) async {
    final auth = _FakeAuth([UnlockResult.failed]);
    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    // Still mounted under the lock screen, but not tappable.
    expect(find.text('RELATORIO-SIGILOSO', skipOffstage: false), findsOneWidget);
  });

  testWidgets('Voltar não fecha telas enquanto está trancado', (tester) async {
    var now = DateTime(2026, 12, 19, 10);
    final auth = _FakeAuth([UnlockResult.unlocked, UnlockResult.failed]);
    await tester.pumpWidget(_app(auth, clock: () => now));
    await tester.pumpAndSettle();
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('FORMULARIO'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 5));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-lock-screen')), findsOneWidget);

    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(find.text('FORMULARIO', skipOffstage: false), findsOneWidget);
  });

  testWidgets('cobre o conteúdo ao sair de cena', (tester) async {
    final auth = _FakeAuth([UnlockResult.unlocked]);
    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byKey(const ValueKey('app-privacy-cover')), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byKey(const ValueKey('app-privacy-cover')), findsNothing);
  });

  testWidgets('sem bloqueio de tela: tenta de novo ao voltar', (tester) async {
    final auth = _FakeAuth([UnlockResult.noScreenLock, UnlockResult.unlocked]);
    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    expect(find.text('Tentar de novo'), findsOneWidget);

    // Owner went to the settings, set a PIN and came back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(auth.calls, 2);
    expect(find.byKey(const ValueKey('app-lock-screen')), findsNothing);
  });
}
