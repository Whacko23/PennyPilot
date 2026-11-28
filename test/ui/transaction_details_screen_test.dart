import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/screens/transactions/transaction_details_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Transaction details handle long text on small screens',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final transaction = TransactionModel()
      ..merchantName =
          'The Extremely Long Merchant Name That Would Usually Overflow'
      ..rawMerchantName =
          'Original Merchant Name That Is Also Very Long To Stress Layout'
      ..amount = 1234.56
      ..date = DateTime(2026, 2, 1, 9, 30)
      ..category = 'Very Long Category Name That Can Overflow'
      ..createdAt = DateTime(2026, 2, 1);

    await tester.pumpWidget(
      ProviderScope(
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MaterialApp(
            home: TransactionDetailsScreen(transaction: transaction),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
