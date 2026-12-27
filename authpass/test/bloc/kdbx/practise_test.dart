import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/practise.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final created = DateTime.utc(2026, 12, 1, 20);
  DateTime day(num days) =>
      created.add(Duration(hours: (days * Duration.hoursPerDay).round()));

  late VaultSetup setup;

  setUp(() {
    setup = VaultSetup((b) => b.createdAt = created);
  });

  void change(void Function(VaultSetupBuilder b) updates) =>
      setup = setup.rebuild(updates);

  /// Opens the vault every day at the same time, and types the password when
  /// asked.
  List<int> askedOn(int days) => [
    for (var i = 0; i <= days; i++) ...[
      if (Practise.isDue(setup, day(i))) ...[
        () {
          change((b) => Practise.typed(b, day(i)));
          return i;
        }(),
      ],
    ],
  ];

  test('the pauses get longer', () {
    expect(askedOn(110), [1, 3, 7, 14, 44, 74, 104]);
    expect(setup.practised, 7);
  });

  test('typing it before it is time only moves the next time', () {
    change((b) => Practise.typed(b, day(0.2)));
    expect(setup.practised, 0);
    expect(Practise.isDue(setup, day(1)), isFalse);
    expect(Practise.isDue(setup, day(1.1)), isTrue);

    change((b) => Practise.typed(b, day(1.1)));
    expect(setup.practised, 1);
    change((b) => Practise.typed(b, day(2)));
    expect(setup.practised, 1);
    expect(Practise.isDue(setup, day(3.1)), isFalse);
    expect(Practise.isDue(setup, day(4)), isTrue);
  });

  test('putting it off is for a day', () {
    change((b) => Practise.later(b, day(1)));
    expect(setup.practised, isNull);
    expect(Practise.isDue(setup, day(1.5)), isFalse);
    expect(Practise.isDue(setup, day(2)), isTrue);
  });

  test('a new password starts again', () {
    askedOn(20);
    change((b) => Practise.startAgain(b, day(20)));
    expect(setup.practised, 0);
    expect(Practise.isDue(setup, day(20)), isFalse);
    expect(Practise.isDue(setup, day(21)), isTrue);
  });

  test('can be off', () {
    change((b) => b.practiseOff = true);
    expect(askedOn(100), isEmpty);
  });

  test('a wrong clock does not end it', () {
    change((b) => Practise.typed(b, day(4000)));
    expect(Practise.isDue(setup, day(2)), isTrue);
  });
}
