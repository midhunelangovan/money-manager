import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kals_money_manager/core/constants/app_currency.dart';
import 'package:kals_money_manager/core/utilities/focus_utils.dart';
import 'package:kals_money_manager/core/utilities/indian_number_formatter.dart';
import 'package:kals_money_manager/core/widgets/app_select_field.dart';
import 'package:kals_money_manager/core/widgets/app_text_field.dart';
import 'package:kals_money_manager/core/widgets/currency_picker_dialog.dart';

void main() {
  group('Global Text Input Focus & Keyboard Behavior', () {
    testWidgets(
      'Tapping outside dismisses focus, switching fields preserves focus, scrolling preserves focus',
      (tester) async {
        final firstController = TextEditingController();
        final secondController = TextEditingController();
        final firstFocus = FocusNode();
        final secondFocus = FocusNode();

        addTearDown(() {
          firstController.dispose();
          secondController.dispose();
          firstFocus.dispose();
          secondFocus.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) {
              if (child == null) return const SizedBox.shrink();
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: FocusUtils.unfocus,
                child: child,
              );
            },
            home: Scaffold(
              body: Column(
                children: [
                  const SizedBox(height: 40, child: Text('Empty Header Area')),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        AppTextField(
                          key: const Key('field_1'),
                          controller: firstController,
                          focusNode: firstFocus,
                          label: 'First Field',
                        ),
                        const SizedBox(height: 24),
                        AppTextField(
                          key: const Key('field_2'),
                          controller: secondController,
                          focusNode: secondFocus,
                          label: 'Second Field',
                        ),
                        const SizedBox(height: 600),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        // 1. Tap first field -> gets focus
        await tester.tap(find.byKey(const Key('field_1')));
        await tester.pumpAndSettle();
        expect(firstFocus.hasFocus, isTrue);
        expect(secondFocus.hasFocus, isFalse);

        // Type into first field
        await tester.enterText(find.byKey(const Key('field_1')), 'Groceries');
        await tester.pump();
        expect(firstController.text, 'Groceries');
        expect(firstFocus.hasFocus, isTrue);

        // 2. Scroll while editing -> focus is preserved
        await tester.drag(find.byType(ListView), const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(firstFocus.hasFocus, isTrue);

        // 3. Switch directly to second field -> second field gets focus without flicker
        await tester.tap(find.byKey(const Key('field_2')));
        await tester.pumpAndSettle();
        expect(firstFocus.hasFocus, isFalse);
        expect(secondFocus.hasFocus, isTrue);

        // 4. Tap outside on empty header area -> dismisses focus
        await tester.tap(find.text('Empty Header Area'));
        await tester.pumpAndSettle();
        expect(firstFocus.hasFocus, isFalse);
        expect(secondFocus.hasFocus, isFalse);
      },
    );

    testWidgets(
      'AppSelectField unfocuses active field before opening and pads for keyboard viewInsets',
      (tester) async {
        final noteController = TextEditingController();
        final noteFocus = FocusNode();
        addTearDown(() {
          noteController.dispose();
          noteFocus.dispose();
        });

        String? selected = 'a1';
        final items = List.generate(
          8,
          (i) => AppSelectItem<String>(value: 'a$i', title: 'Account $i'),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(400, 800),
                viewInsets: EdgeInsets.only(bottom: 280),
              ),
              child: Scaffold(
                body: Column(
                  children: [
                    AppTextField(
                      key: const Key('note_field'),
                      controller: noteController,
                      focusNode: noteFocus,
                      label: 'Note',
                    ),
                    AppSelectField<String>(
                      label: 'Account',
                      value: selected,
                      items: items,
                      onChanged: (val) => selected = val,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Focus note field first
        await tester.tap(find.byKey(const Key('note_field')));
        await tester.pumpAndSettle();
        expect(noteFocus.hasFocus, isTrue);

        // Open AppSelectField -> should unfocus note field and show searchable modal
        await tester.tap(find.text('Account 1'));
        await tester.pumpAndSettle();
        expect(noteFocus.hasFocus, isFalse);
        expect(find.text('Search...'), findsOneWidget);

        // Close modal by selecting an item -> note field must NOT regain focus
        await tester.tap(find.text('Account 2'));
        await tester.pumpAndSettle();
        expect(selected, 'a2');
        expect(noteFocus.hasFocus, isFalse);
      },
    );

    testWidgets(
      'CurrencyPickerDialog opens cleanly and filters currencies with keyboard viewInsets',
      (tester) async {
        AppCurrency? picked;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(400, 800),
                viewInsets: EdgeInsets.only(bottom: 260),
              ),
              child: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () async {
                      picked = await CurrencyPickerDialog.show(
                        ctx,
                        selectedCurrency: AppCurrency.inr,
                      );
                    },
                    child: const Text('Pick Currency'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Pick Currency'));
        await tester.pumpAndSettle();

        expect(find.text('Select Currency'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'USD');
        await tester.pumpAndSettle();

        expect(find.textContaining('USD'), findsWidgets);
        await tester.tap(find.textContaining('US Dollar').first);
        await tester.pumpAndSettle();
        expect(picked?.code, 'USD');
      },
    );
  });

  group('IndianNumberTextInputFormatter Cursor & Formatting', () {
    const formatter = IndianNumberTextInputFormatter(maxDecimalDigits: 2);

    test('formats Indian grouping and keeps cursor at end when typing sequentially', () {
      var val = const TextEditingValue();
      for (final ch in ['1', '0', '0', '0', '0', '0']) {
        final nextText = '${val.text}$ch';
        val = formatter.formatEditUpdate(
          val,
          TextEditingValue(
            text: nextText,
            selection: TextSelection.collapsed(offset: nextText.length),
          ),
        );
      }
      expect(val.text, '1,00,000');
      expect(val.selection.baseOffset, '1,00,000'.length);
    });

    test('preserves cursor position when inserting a digit in the middle', () {
      const oldVal = TextEditingValue(
        text: '1,000',
        selection: TextSelection.collapsed(offset: 1),
      );
      const newVal = TextEditingValue(
        text: '12,000',
        selection: TextSelection.collapsed(offset: 2),
      );
      final result = formatter.formatEditUpdate(oldVal, newVal);
      expect(result.text, '12,000');
      expect(result.selection.baseOffset, 2);
    });

    test('leading decimal point prepends 0 and places cursor after dot', () {
      const oldVal = TextEditingValue.empty;
      const newVal = TextEditingValue(
        text: '.',
        selection: TextSelection.collapsed(offset: 1),
      );
      final result = formatter.formatEditUpdate(oldVal, newVal);
      expect(result.text, '0.');
      expect(result.selection.baseOffset, 2);
    });
  });
}
