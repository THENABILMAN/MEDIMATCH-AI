import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medimatch/api/api.dart';
import 'package:medimatch/api/models.dart';
import 'package:medimatch/patient/cart_screen.dart';
import 'package:medimatch/patient/checkout_screen.dart';
import 'package:medimatch/patient/medicines_screen.dart';
import 'package:medimatch/patient/order_screen.dart';
import 'package:medimatch/patient/prescription_screen.dart';
import 'package:medimatch/patient/records_screen.dart';
import 'package:medimatch/pharmacy/order_screen.dart';
import 'package:medimatch/pharmacy/orders_screen.dart';
import 'package:medimatch/pharmacy/settings_screen.dart';
import 'package:medimatch/pharmacy/stock_screen.dart';
import 'package:medimatch/widgets/common.dart';
import 'package:medimatch/widgets/medicines.dart';

import 'fake_server.dart';

Json medicine(String id, String name, {double price = 1.2, bool inStock = true, String strength = '500 mg'}) => {
      'id': id,
      'name': name,
      'generic_name': 'Paracetamol',
      'strength': strength,
      'form': 'Tablet',
      'manufacturer': 'Beximco',
      'price_bdt': price,
      'in_stock': inStock,
    };

final napa = medicine('m1', 'Napa');
final ace = medicine('m2', 'Ace', price: 1.5);

Json line(String name, String match, List<Json> options, {int? quantity, String? suggestion}) => {
      'written': name,
      'name': name,
      'strength': '500 mg',
      'form': 'Tablet',
      'dose': '1+0+1',
      'duration': '5 days',
      'match': match,
      'options': options,
      'suggestion': suggestion,
      'quantity': quantity,
    };

Json pharmacyJson({bool isOpen = true, String? payTo}) => {
      'id': 'ph1',
      'name': 'Lazz Pharma',
      'address': null,
      'phone': '01700000000',
      'is_open': isOpen,
      'delivery_fee_bdt': 50,
      'delivery_fee_outside_bdt': 120,
      'payment_number': payTo,
    };

Json cartJson({int quantity = 10, bool isOpen = true, bool hasPrescription = true, String? payTo}) => {
      'pharmacy': pharmacyJson(isOpen: isOpen, payTo: payTo),
      'items': [
        {'medicine': napa, 'quantity': quantity, 'line_total_bdt': quantity * 1.2},
      ],
      'subtotal_bdt': (quantity * 1.2).round(),
      'has_prescription': hasPrescription,
    };

final emptyCart = {
  'pharmacy': null,
  'items': <Json>[],
  'subtotal_bdt': 0,
  'has_prescription': false,
};

Json orderJson({bool monthly = false, bool repeatDue = false, String status = 'placed', String method = 'cash', String payment = 'on_delivery', List<Json>? sources}) => {
      'id': 'o1',
      'order_no': 1001,
      'status': status,
      'pharmacy': pharmacyJson(),
      'recipient_name': 'Rima Akter',
      'phone': '01712345678',
      'full_address': 'House 1, Road 2, Dhanmondi, Dhaka City Corporation, Dhaka City',
      'note': null,
      'monthly': monthly,
      'repeat_due': repeatDue,
      'items': [
        {'id': 'i1', 'name': 'Napa', 'strength': '500 mg', 'form': 'Tablet', 'unit_price_bdt': 1.2, 'quantity': 10, 'prescription_id': 'p1'},
        {'id': 'i2', 'name': 'Orsaline', 'form': 'Saline', 'unit_price_bdt': 6, 'quantity': 2},
      ],
      'subtotal_bdt': 24,
      'delivery_fee_bdt': 50,
      'total_bdt': 74,
      'payment_method': method,
      'payment_status': payment,
      'sender_number': method == 'cash' ? null : '01811111111',
      'transaction_id': method == 'cash' ? null : '8N7A6D5EKL',
      'placed_at': '2026-12-16T06:00:00Z',
      'accepted_at': status == 'placed' ? null : '2026-12-16T06:10:00Z',
      'sources': ?sources,
    };

/// Hands back a photo without opening a camera.
class FakePicker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async =>
      XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'page.jpg');
}

void main() {
  late FakeServer server;

  setUp(() {
    server = FakeServer()
      ..on('GET /cart', (_) => cartJson())
      ..on('GET /orders/me', (_) => <Json>[])
      ..on('GET /medicines/delivery-areas', (_) => [
            {
              'name': 'Dhaka City',
              'districts': [
                {'name': 'Dhaka City Corporation', 'areas': ['Adabor', 'Dhanmondi', 'Mirpur 13']},
              ],
            },
            {
              'name': 'Sylhet',
              'districts': [
                {'name': 'Habiganj', 'areas': <String>[]},
                {'name': 'Sylhet', 'areas': <String>[]},
              ],
            },
          ])
      ..on('GET /prescriptions/p1/url', (_) => {'url': 'https://photos.test/p1'})
      ..on('GET /me', (_) => {'id': 'u1', 'role': 'patient', 'full_name': 'Rima Akter', 'phone': '01712345678'});
    Api.instance = server.api;
  });

  Iterable<http.Request> sent(String method, String path) =>
      server.requests.where((r) => r.method == method && r.url.path == path);
  Json body(String method, String path) => jsonDecode(sent(method, path).last.body) as Json;
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, label)).enabled;

  Future<void> choose(WidgetTester tester, String label, String place) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, place));
    await tester.pumpAndSettle();
  }

  test('a coupon is rounded as the database does', () {
    final ten = CouponOffer(code: 'SAVE10', percentOff: 10, minSubtotal: 100);
    expect(ten.off(205), 21);
    expect(ten.off(204), 20);
    expect(ten.off(99), 0);
    expect(CouponOffer(code: 'X', percentOff: 90, minSubtotal: 0).off(1), 0);
  });

  test('a price shows paisa only when it has them', () {
    expect(formatPrice(1.2), '৳1.20');
    expect(formatPrice(1250), '৳1,250');
  });

  testWidgets('a photo is read, and only an exact match is chosen for the patient', (tester) async {
    tall(tester);
    server
      ..on('POST /prescriptions', (_) => {
            'id': 'p1',
            'lines': [
              line('Napa', 'sure', [napa], quantity: 10),
              line('Acee', 'check', [ace]),
              line('Zzz', 'none', []),
            ],
          })
      ..on('POST /cart/items', (_) => cartJson());
    await tester.pumpWidget(app(MedicinesScreen(onOpenRecords: () {}, picker: FakePicker())));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('prescription-camera')));
    await tester.pumpAndSettle();

    expect(find.text('Check your medicines'), findsOneWidget);
    expect(find.text('1 medicine still needs your choice.'), findsOneWidget);
    expect(enabled(tester, 'Add 1 medicine to cart'), isFalse);

    await tester.tap(find.text('Ace 500 mg'));
    await tester.pumpAndSettle();
    // Its dose was not clear, so the patient is told to enter how many
    expect(find.text('The dose was not clear. Enter how many you need.'), findsOneWidget);
    await tester.tap(find.byTooltip('One more Tablet Acee 500 mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 2 medicines to cart'));
    await tester.pumpAndSettle();

    expect(body('POST', '/cart/items')['items'], [
      {'medicine_id': 'm1', 'quantity': 10, 'prescription_id': 'p1'},
      {'medicine_id': 'm2', 'quantity': 2, 'prescription_id': 'p1'},
    ]);
    expect(find.text('Your cart'), findsOneWidget);
  });

  testWidgets('one option is recommended with a reason, and still left to the patient', (tester) async {
    tall(tester);
    final read = PrescriptionRead.fromJson({
      'id': 'p1',
      'lines': [
        line('Paracetamol', 'check', [napa, ace], suggestion: 'same'),
        line('Acee', 'check', [ace, napa], suggestion: 'closest'),
        line('Xyz', 'check', [ace, napa]),
      ],
    });
    await tester.pumpWidget(app(PrescriptionScreen.photo(read)));
    await tester.pumpAndSettle();
    expect(find.text('Recommended'), findsOneWidget);
    expect(find.text('Closest match'), findsOneWidget);
    expect(find.textContaining('lowest price'), findsOneWidget);
    expect(find.textContaining('not sure enough to recommend one'), findsOneWidget);
    expect(find.text('3 medicines still need your choice.'), findsOneWidget);
  });

  testWidgets('a patient can leave out an exact match', (tester) async {
    tall(tester);
    final read = PrescriptionRead.fromJson({
      'id': 'p1',
      'lines': [
        line('Napa', 'sure', [napa, ace], quantity: 10),
      ],
    });
    await tester.pumpWidget(app(PrescriptionScreen.photo(read)));
    await tester.pumpAndSettle();
    expect(find.text('Ace 500 mg'), findsNothing);
    await tester.tap(find.text('Change or leave out'));
    await tester.pumpAndSettle();
    expect(find.text('Ace 500 mg'), findsOneWidget);
    await tester.tap(find.text('Leave this out'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Choose a medicine to add'), isFalse);
  });

  testWidgets('a match that is out of stock is not chosen', (tester) async {
    tall(tester);
    final read = PrescriptionRead.fromJson({
      'id': 'p1',
      'lines': [
        line('Napa', 'sure', [medicine('m1', 'Napa', inStock: false)], quantity: 10),
      ],
    });
    await tester.pumpWidget(app(PrescriptionScreen.photo(read)));
    await tester.pumpAndSettle();
    expect(find.text('Out of stock'), findsOneWidget);
    expect(enabled(tester, 'Choose a medicine to add'), isFalse);
  });

  testWidgets('two lines for one product are added together', (tester) async {
    tall(tester);
    server.on('POST /cart/items', (_) => cartJson());
    final read = PrescriptionRead.fromJson({
      'id': 'p1',
      'lines': [
        line('Napa', 'sure', [napa], quantity: 10),
        line('Napa', 'sure', [napa], quantity: 5),
      ],
    });
    await tester.pumpWidget(app(PrescriptionScreen.photo(read)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 2 medicines to cart'));
    await tester.pumpAndSettle();
    expect(body('POST', '/cart/items')['items'], [
      {'medicine_id': 'm1', 'quantity': 15, 'prescription_id': 'p1'},
    ]);
  });

  testWidgets('an unreadable photo still lets the patient search', (tester) async {
    tall(tester);
    server
      ..on('GET /medicines', (_) => [napa])
      ..on('POST /cart/items', (_) => cartJson());
    await tester.pumpWidget(app(PrescriptionScreen.photo(PrescriptionRead(id: 'p1', lines: const []))));
    await tester.pumpAndSettle();
    expect(find.textContaining('We could not read this photo'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('medicine-search')), 'napa');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(sent('GET', '/medicines').single.url.queryParameters['search'], 'napa');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Add'));
    await tester.pumpAndSettle();
    expect(body('POST', '/cart/items')['items'], [
      {'medicine_id': 'm1', 'quantity': 1, 'prescription_id': 'p1'},
    ]);
    expect(find.text('Go to cart'), findsOneWidget);
  });

  testWidgets('a doctor’s record leads to its medicines', (tester) async {
    tall(tester);
    server
      ..on('GET /records/r1', (_) => {
            'id': 'r1',
            'status': 'sent',
            'doctor': {'id': 'd1', 'full_name': 'Dr. Ayesha Rahman'},
            'patient': {'id': 'p1', 'full_name': 'Rima Akter'},
            'medicines': [
              {'name': 'Napa 500 mg'},
            ],
            'sent_at': '2026-12-16T06:00:00Z',
            'created_at': '2026-12-16T06:00:00Z',
          })
      ..on('GET /prescriptions/from-record/r1', (_) => [
            line('Napa', 'sure', [napa], quantity: 10),
          ])
      ..on('POST /cart/items', (_) => cartJson());
    await tester.pumpWidget(app(const RecordDetailScreen(recordId: 'r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('order-medicines')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 medicine to cart'));
    await tester.pumpAndSettle();
    expect(body('POST', '/cart/items')['items'], [
      {'medicine_id': 'm1', 'quantity': 10, 'record_id': 'r1'},
    ]);
  });

  testWidgets('quick presses are all counted, and no late answer undoes them', (tester) async {
    tall(tester);
    final answers = <Completer<void>>[];
    server.on('PATCH /cart/items/m1', (request) async {
      final wait = Completer<void>();
      answers.add(wait);
      await wait.future;
      return cartJson(quantity: (jsonDecode(request.body) as Json)['quantity'] as int);
    });
    await tester.pumpWidget(app(const CartScreen()));
    await tester.pumpAndSettle();
    final more = find.byTooltip('One more Napa 500 mg');
    for (var press = 0; press < 3; press++) {
      await tester.tap(more);
      await tester.pump();
    }
    expect(find.text('13'), findsOneWidget);
    expect(enabled(tester, 'Continue to delivery'), isFalse);

    // Answers come back one at a time, and the older ones do not show
    for (var answer = 0; answer < 3; answer++) {
      expect(answers, hasLength(answer + 1));
      answers[answer].complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('13'), findsOneWidget);
    }
    await tester.pumpAndSettle();
    expect(find.text('৳16'), findsOneWidget);
    expect(enabled(tester, 'Continue to delivery'), isTrue);
  });

  testWidgets('a refused change goes back to what the server has', (tester) async {
    tall(tester);
    server.on('PATCH /cart/items/m1', (_) => http.Response(jsonEncode({'detail': 'Not available'}), 409));
    await tester.pumpWidget(app(const CartScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('One more Napa 500 mg'));
    await tester.pumpAndSettle();
    expect(find.text('Not available'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
  });

  testWidgets('a patient changes the brand', (tester) async {
    tall(tester);
    server
      ..on('GET /medicines/m1/alternatives', (_) => [ace])
      ..on('PATCH /cart/items/m1', (_) => cartJson());
    await tester.pumpWidget(app(const CartScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other brands'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ask your doctor or the pharmacist'), findsOneWidget);
    await tester.tap(find.text('Use this'));
    await tester.pumpAndSettle();
    expect(body('PATCH', '/cart/items/m1'), {'swap_to': 'm2'});
  });

  testWidgets('a cart without a prescription, or a closed pharmacy, cannot go on', (tester) async {
    tall(tester);
    server.on('GET /cart', (_) => cartJson(hasPrescription: false));
    await tester.pumpWidget(app(const CartScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Add a prescription before you order'), findsOneWidget);
    expect(enabled(tester, 'Continue to delivery'), isFalse);

    server.on('GET /cart', (_) => cartJson(isOpen: false));
    await tester.pumpWidget(app(CartScreen(key: UniqueKey())));
    await tester.pumpAndSettle();
    expect(find.text('Lazz Pharma is not taking orders right now.'), findsOneWidget);
    expect(enabled(tester, 'Continue to delivery'), isFalse);
  });

  testWidgets('an empty cart says so', (tester) async {
    server.on('GET /cart', (_) => emptyCart);
    await tester.pumpWidget(app(const CartScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Your cart is empty'), findsOneWidget);
  });

  testWidgets('a patient orders with cash, and a short address is caught first', (tester) async {
    tall(tester);
    server
      ..on('POST /orders', (_) => orderJson())
      ..on('GET /orders/o1', (_) => orderJson());
    await tester.pumpWidget(app(CheckoutScreen(cart: Cart.fromJson(cartJson()))));
    await tester.pumpAndSettle();
    // No payment number, so there is nothing to choose
    expect(find.text('bKash or Nagad'), findsNothing);
    await tester.enterText(find.byKey(const Key('order-address')), 'Dhaka');
    await tester.tap(find.text('Place order'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a region.'), findsOneWidget);
    await choose(tester, 'Region', 'Dhaka City');
    // The only city there is chosen already
    expect(find.text('Dhaka City Corporation'), findsOneWidget);
    await choose(tester, 'Area (optional)', 'Dhanmondi');
    await tester.tap(find.text('Place order, ৳62'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the full address, so the delivery can find you.'), findsOneWidget);
    expect(sent('POST', '/orders'), isEmpty);

    await tester.enterText(find.byKey(const Key('order-address')), 'House 1, Road 2, Dhanmondi, Dhaka');
    await tester.tap(find.text('Place order, ৳62'));
    await tester.pumpAndSettle();
    expect(body('POST', '/orders'), {
      'recipient_name': 'Rima Akter',
      'phone': '01712345678',
      'region': 'Dhaka City',
      'district': 'Dhaka City Corporation',
      'area': 'Dhanmondi',
      'address': 'House 1, Road 2, Dhanmondi, Dhaka',
      'note': '',
      'monthly': false,
      'coupon_code': null,
      'expected_total_bdt': 62,
      'payment': null,
    });
    expect(find.text('Order 1001'), findsOneWidget);
    expect(find.text('Pay ৳74 when it arrives'), findsOneWidget);
  });

  testWidgets('a patient pays by Nagad with the order', (tester) async {
    tall(tester);
    server
      ..on('POST /orders', (_) => orderJson(method: 'nagad', payment: 'checking'))
      ..on('GET /orders/o1', (_) => orderJson(method: 'nagad', payment: 'checking'));
    await tester.pumpWidget(app(CheckoutScreen(cart: Cart.fromJson(cartJson(payTo: '01999999999')))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('order-address')), 'House 1, Road 2, Dhanmondi, Dhaka');
    await tester.tap(find.text('bKash or Nagad'));
    await tester.pumpAndSettle();
    // Nobody is asked for money before the amount is known
    expect(find.text('01999999999'), findsNothing);
    await choose(tester, 'Region', 'Dhaka City');
    expect(find.text('01999999999'), findsOneWidget);
    await tester.tap(find.text('Nagad'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Your Nagad number'), '018 1111 1111');
    await tester.enterText(find.widgetWithText(TextFormField, 'Transaction ID'), '8n7a6d5ekl');
    await tester.tap(find.text('Place order, ৳62'));
    await tester.pumpAndSettle();
    expect(body('POST', '/orders')['payment'],
        {'method': 'nagad', 'sender_number': '01811111111', 'transaction_id': '8N7A6D5EKL'});
    expect(find.text('The pharmacy is checking your payment'), findsOneWidget);
  });

  testWidgets('a price that moved shows the new total and keeps the address', (tester) async {
    tall(tester);
    server
      ..on('POST /orders', (_) => http.Response(jsonEncode({'detail': 'The total has changed'}), 409))
      ..on('GET /cart', (_) => cartJson(quantity: 20));
    await tester.pumpWidget(app(CheckoutScreen(cart: Cart.fromJson(cartJson()))));
    await tester.pumpAndSettle();
    await choose(tester, 'Region', 'Dhaka City');
    await tester.enterText(find.byKey(const Key('order-address')), 'House 1, Road 2, Dhanmondi, Dhaka');
    await tester.tap(find.text('Place order, ৳62'));
    await tester.pumpAndSettle();
    expect(find.text('The total has changed'), findsOneWidget);
    expect(enabled(tester, 'Place order, ৳74'), isTrue);
    expect(find.text('House 1, Road 2, Dhanmondi, Dhaka'), findsOneWidget);
  });

  testWidgets('another region costs more, and a coupon and the monthly box go with the order', (tester) async {
    tall(tester);
    server
      ..on('GET /cart', (_) => cartJson(quantity: 200))
      ..on('POST /cart/coupon', (_) => http.Response(jsonEncode({'detail': 'This coupon code is not valid.'}), 404))
      ..on('POST /orders', (_) => orderJson(monthly: true))
      ..on('POST /orders/o1/stop-monthly', (_) {
        server.on('GET /orders/o1', (_) => orderJson());
        return orderJson();
      })
      ..on('GET /orders/o1', (_) => orderJson(monthly: true));
    await tester.pumpWidget(app(CheckoutScreen(cart: Cart.fromJson(cartJson(quantity: 200)))));
    await tester.pumpAndSettle();
    await choose(tester, 'Region', 'Dhaka City');
    await choose(tester, 'Area (optional)', 'Adabor');
    await tester.tap(find.text('Dhaka City'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('place-search')), 'syl');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Sylhet'));
    await tester.pumpAndSettle();
    // The old city and area do not belong to the new region
    expect(find.text('Adabor'), findsNothing);
    expect(find.text('Dhaka City Corporation'), findsNothing);
    await choose(tester, 'City or district', 'Habiganj');
    expect(find.text('Place order, ৳360'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('coupon')), 'nope');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('This coupon code is not valid.'), findsOneWidget);
    server.on('POST /cart/coupon', (_) => {'code': 'SAVE10', 'percent_off': 10, 'min_subtotal_bdt': 100});
    await tester.enterText(find.byKey(const Key('coupon')), 'save10');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('-৳24'), findsOneWidget);

    await tester.tap(find.text('I want to buy these every month'));
    await tester.enterText(find.byKey(const Key('order-address')), 'House 1, Road 2');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Place order, ৳336'));
    await tester.pumpAndSettle();
    final order = body('POST', '/orders');
    expect([order['region'], order['district'], order['area']], ['Sylhet', 'Habiganj', '']);
    expect([order['monthly'], order['coupon_code'], order['expected_total_bdt']], [true, 'SAVE10', 336]);

    await tester.tap(find.text('Stop reminding me'));
    await tester.pumpAndSettle();
    expect(find.text('Stop reminding me'), findsNothing);
  });

  testWidgets('a monthly order is offered again after a month', (tester) async {
    tall(tester);
    server
      ..on('GET /orders/me', (_) => [orderJson(status: 'delivered', monthly: true, repeatDue: true)])
      ..on('POST /orders/o1/repeat', (_) => cartJson());
    await tester.pumpWidget(app(MedicinesScreen(onOpenRecords: () {})));
    await tester.pumpAndSettle();
    expect(find.text('Time to buy your monthly medicines'), findsOneWidget);
    await tester.tap(find.text('Buy again'));
    await tester.pumpAndSettle();
    expect(find.text('Your cart'), findsOneWidget);
    expect(sent('POST', '/orders'), isEmpty);
  });

  testWidgets('an order moves on by itself while the patient watches', (tester) async {
    tall(tester);
    server.on('GET /orders/o1', (_) => orderJson());
    await tester.pumpWidget(app(const OrderScreen(orderId: 'o1')));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for the pharmacy'), findsOneWidget);
    expect(find.text('Cancel order'), findsOneWidget);

    server.on('GET /orders/o1', (_) => orderJson(status: 'packed'));
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('Packed'), findsOneWidget);
    // Too late to cancel once it is packed
    expect(find.text('Cancel order'), findsNothing);

    // Leaving tells the list behind it to load again
    final before = medicinesChanged.value;
    await tester.pumpWidget(const SizedBox());
    expect(medicinesChanged.value, greaterThan(before));
  });

  testWidgets('a patient cancels an order', (tester) async {
    tall(tester);
    server
      ..on('GET /orders/o1', (_) => orderJson())
      ..on('POST /orders/o1/cancel', (_) {
        server.on('GET /orders/o1', (_) => orderJson(status: 'cancelled', payment: 'not_paid'));
        return orderJson(status: 'cancelled');
      });
    await tester.pumpWidget(app(const OrderScreen(orderId: 'o1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel order'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel order'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsWidgets);
    expect(find.text('Nothing to pay'), findsOneWidget);
  });

  group('the pharmacy', () {
    final sources = [
      {
        'kind': 'photo',
        'id': 'p1',
        'lines': ['Tab. Napa 500 mg 1+0+1 5 days'],
      },
    ];

    testWidgets('sees new orders and accepts one', (tester) async {
      tall(tester);
      var opened = 0;
      server
        ..on('GET /pharmacy/orders', (_) => [orderJson()])
        ..on('GET /pharmacy/orders/o1', (_) => orderJson(sources: sources))
        ..on('POST /pharmacy/orders/o1/accept', (_) {
          server.on('GET /pharmacy/orders/o1', (_) => orderJson(status: 'accepted', sources: sources));
          return orderJson(status: 'accepted');
        });
      await tester.pumpWidget(app(PharmacyOrdersScreen(onChanged: () => opened++)));
      await tester.pumpAndSettle();
      expect(sent('GET', '/pharmacy/orders').single.url.queryParameters['view'], 'new');
      await tester.tap(find.text('Rima Akter'));
      await tester.pumpAndSettle();

      expect(find.text('Tab. Napa 500 mg 1+0+1 5 days'), findsOneWidget);
      // Orsaline came from no prescription
      expect(find.text('Added by the patient'), findsOneWidget);
      await tester.tap(find.text('Accept order'));
      await tester.pumpAndSettle();
      expect(find.text('Order accepted'), findsOneWidget);
      expect(find.text('Mark as packed'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(opened, 1);
    });

    testWidgets('turns an order down with a reason, saying the money never came', (tester) async {
      tall(tester);
      server
        ..on('GET /pharmacy/orders/o1', (_) => orderJson(method: 'bkash', payment: 'checking', sources: sources))
        ..on('POST /pharmacy/orders/o1/reject', (_) => orderJson(status: 'rejected'));
      await tester.pumpWidget(app(const PharmacyOrderScreen(orderId: 'o1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('৳74 arrived from 01811111111 with ID 8N7A6D5EKL'), findsOneWidget);
      await tester.tap(find.text('Turn down'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Turn down'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a reason.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('ask-text')), 'No payment came');
      await tester.tap(find.text('The payment never arrived'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Turn down'));
      await tester.pumpAndSettle();
      expect(body('POST', '/pharmacy/orders/o1/reject'), {'reason': 'No payment came', 'money_received': false});
    });

    testWidgets('records a refund', (tester) async {
      tall(tester);
      server
        ..on('GET /pharmacy/orders/o1',
            (_) => orderJson(status: 'cancelled', method: 'bkash', payment: 'refund_due', sources: sources))
        ..on('POST /pharmacy/orders/o1/refund', (_) => orderJson(status: 'cancelled'));
      await tester.pumpWidget(app(const PharmacyOrderScreen(orderId: 'o1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record refund'));
      await tester.pumpAndSettle();
      // It was accepted, so the money had arrived
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.enterText(find.byKey(const Key('ask-text')), 'abc123xyz');
      await tester.tap(find.text('Save refund'));
      await tester.pumpAndSettle();
      expect(body('POST', '/pharmacy/orders/o1/refund'), {'transaction_id': 'ABC123XYZ'});
    });

    testWidgets('changes a price and marks a medicine out of stock', (tester) async {
      tall(tester);
      server
        ..on('GET /pharmacy/medicines', (_) => {
              'items': [napa],
              'total': 10538,
            })
        ..on('PUT /pharmacy/medicines/m1', (_) => medicine('m1', 'Napa', price: 2, inStock: false));
      await tester.pumpWidget(app(const StockScreen()));
      await tester.pumpAndSettle();
      expect(find.text('1 of 10,538'), findsOneWidget);
      await tester.tap(find.text('Napa 500 mg'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('medicine-price')), '0');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a price above zero.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('medicine-price')), '2');
      await tester.tap(find.byType(Switch));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(body('PUT', '/pharmacy/medicines/m1'), {'price_bdt': 2, 'in_stock': false});
      expect(find.text('Out of stock'), findsOneWidget);
      expect(find.text('৳2 each'), findsOneWidget);
    });

    testWidgets('closes for the day', (tester) async {
      tall(tester);
      server
        ..on('GET /pharmacy/me', (_) => pharmacyJson())
        ..on('PUT /pharmacy/me', (_) => pharmacyJson(isOpen: false));
      await tester.pumpWidget(app(const PharmacySettingsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.enterText(find.byKey(const Key('delivery-fee')), '60');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(body('PUT', '/pharmacy/me'), {
        'is_open': false,
        'delivery_fee_bdt': 60,
        'delivery_fee_outside_bdt': 120,
        'address': '',
        'phone': '01700000000',
        'payment_number': '',
      });
    });
  });
}
