import 'package:evox_app/core/operator/lock_test_platform.dart';
import 'package:evox_app/core/providers.dart';
import 'package:evox_app/features/locktest/presentation/lock_test_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements LockTestPlatform {
  String? pin;
  int started = 0;

  @override
  Future<bool> hasPin() async => pin != null;
  @override
  Future<bool> savePin(String value) async {
    if (value.length < 4) return false;
    pin = value;
    return true;
  }

  @override
  Future<void> deletePin() async => pin = null;
  @override
  Future<bool> startTest({int delaySeconds = 20}) async {
    started++;
    return pin != null;
  }

  @override
  Future<String> log() async => started > 0 ? 'ফলাফল: ফোন এখন লক? false' : '';
}

Widget _app(_Fake fake) => ProviderScope(
      overrides: [lockTestProvider.overrideWithValue(fake)],
      child: const MaterialApp(home: LockTestPage()),
    );

void main() {
  testWidgets('saves a PIN, starts the test and shows the log', (tester) async {
    final fake = _Fake();
    await tester.pumpWidget(_app(fake));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('pin-field')), '1234');
    await tester.tap(find.byKey(const Key('pin-save')));
    await tester.pumpAndSettle();
    expect(fake.pin, '1234');
    expect(find.byKey(const Key('pin-field')), findsNothing); // the PIN is not shown again

    await tester.tap(find.byKey(const Key('test-start')));
    await tester.pumpAndSettle();
    expect(fake.started, 1);
    expect(find.textContaining('ফলাফল: ফোন এখন লক?'), findsOneWidget);
  });

  testWidgets('a too short PIN is refused', (tester) async {
    final fake = _Fake();
    await tester.pumpWidget(_app(fake));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pin-field')), '12');
    await tester.tap(find.byKey(const Key('pin-save')));
    await tester.pumpAndSettle();
    expect(fake.pin, isNull);
    expect(find.textContaining('৪ থেকে ৮'), findsOneWidget);
  });
}
