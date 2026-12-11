import 'dart:convert';
import 'package:offline_pay/core.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

late SimpleKeyPair serverKey;
late List<int> serverPub;

Future<Map<String, dynamic>> fakeRegister(
        String owner, String publicKey, int amount) =>
    signMsg(serverKey, {
      'type': 'wallet',
      'wallet': randomId(),
      'owner': owner,
      'key': publicKey,
      'loaded': amount,
      'expires': nowSeconds() + 7 * 24 * 3600,
    });

Future<Wallet> newWallet([String name = 'Ravi', int amount = 500]) =>
    Wallet.create(
        owner: name, amount: amount, pin: '1234', register: fakeRegister);

Wallet clone(Wallet w) =>
    Wallet.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);

void main() {
  billIdTests();
  setUpAll(() async {
    kdfIterations = 1000;
    serverKey = await Ed25519().newKeyPairFromSeed(List<int>.filled(32, 9));
    serverPub = (await serverKey.extractPublicKey()).bytes;
  });
  tearDown(() => now = DateTime.now);

  test('messages made by the Python server verify in Dart', () async {
    final pyPub = base64Decode('iojj3XQJ8ZX9UtstPLpdcspnCb8dlBIb83SIAbQPb1w=');
    final cert = await verifyMsg(pyPub, jsonDecode(r'''{"d": "{\"expires\":4102444800,\"key\":\"gTl3Dqh9F19Wo1Rmw0x+zMuNipG07jeiXfYPW4/Js5Q=\",\"loaded\":500,\"owner\":\"Vec\",\"type\":\"wallet\",\"wallet\":\"vec-wallet\"}", "s": "DUdLeMJBm86gXl+R+fDb2SUWYho/tsZXlMqBA0znJSKQL4jCa1gB/EJ4arzr9ImgOkvmG4wf6s4FYWx9jDuYDA=="}'''));
    expect(cert['wallet'], 'vec-wallet');
    final pay = await verifyMsg(
        base64Decode(cert['key'] as String), jsonDecode(r'''{"d": "{\"amount\":50,\"day\":\"2026-12-06\",\"day_spent\":50,\"nonce\":\"n1\",\"previous\":\"\",\"seq\":1,\"shop\":\"Canteen\",\"total_spent\":50,\"wallet\":\"vec-wallet\"}", "s": "miOkdmoyfP1UwS/ItWjVLTaM0rPu2zOk82sOUwILsMLPVfxM3KoN483FAMeyhTuIBwYzLM5STcD+q9Ep56RABA=="}'''));
    expect(pay['amount'], 50);
    expect(
        verifyMsg(serverPub, jsonDecode(r'''{"d": "{\"expires\":4102444800,\"key\":\"gTl3Dqh9F19Wo1Rmw0x+zMuNipG07jeiXfYPW4/Js5Q=\",\"loaded\":500,\"owner\":\"Vec\",\"type\":\"wallet\",\"wallet\":\"vec-wallet\"}", "s": "DUdLeMJBm86gXl+R+fDb2SUWYho/tsZXlMqBA0znJSKQL4jCa1gB/EJ4arzr9ImgOkvmG4wf6s4FYWx9jDuYDA=="}''')),
        throwsA(isA<PaymentError>()));
  });

  test('genuine payment is accepted', () async {
    final w = await newWallet();
    final shop = Merchant('Canteen');
    final qr = await w.pay(shop.createBill(50), '1234');
    expect(await shop.accept(serverPub, qr), 50);
    expect(w.balance, 450);
    expect(shop.pending.length, 1);
  });

  test('shop keeps a daily summary that survives save and load', () async {
    final w = await newWallet();
    final shop = Merchant('Canteen');
    await shop.accept(serverPub, await w.pay(shop.createBill(50), '1234'));
    await shop.accept(serverPub, await w.pay(shop.createBill(20), '1234'));
    expect(shop.todaySummary(), (2, 70));
    final again = Merchant.fromJson(jsonDecode(jsonEncode(shop.toJson())) as Map<String, dynamic>);
    expect(again.todaySummary(), (2, 70));
    // an old saved shop without a ledger still loads
    final old = shop.toJson()..remove('ledger');
    expect(Merchant.fromJson(old).todaySummary(), (0, 0));
  });

  test('a bill can be paid only once', () async {
    final w = await newWallet();
    final shop = Merchant('Canteen');
    final qr = await w.pay(shop.createBill(50), '1234');
    await shop.accept(serverPub, qr);
    expect(shop.accept(serverPub, qr), throwsA(isA<PaymentError>()));
  });

  test('edited payment is rejected', () async {
    final w = await newWallet();
    final shop = Merchant('Canteen');
    final m = jsonDecode(await w.pay(shop.createBill(50), '1234'))
        as Map<String, dynamic>;
    final changed =
        (m['pay']['d'] as String).replaceFirst('"amount":50', '"amount":5');
    expect(changed, isNot(m['pay']['d']));
    m['pay']['d'] = changed;
    expect(shop.accept(serverPub, jsonEncode(m)), throwsA(isA<PaymentError>()));
  });

  test('wallet from another server is rejected', () async {
    final w = await newWallet();
    final other = Ed25519().newKeyPairFromSeed(List<int>.filled(32, 5));
    final otherPub = (await (await other).extractPublicKey()).bytes;
    final shop = Merchant('Canteen');
    final qr = await w.pay(shop.createBill(50), '1234');
    expect(shop.accept(otherPub, qr), throwsA(isA<PaymentError>()));
  });

  test('three wrong PINs lock the wallet', () async {
    final w = await newWallet();
    final shop = Merchant('Canteen');
    for (final pin in ['0000', '1111', '2222', '1234']) {
      await expectLater(
          w.pay(shop.createBill(10), pin), throwsA(isA<PaymentError>()));
    }
    expect(w.balance, 500);
  });

  test('daily limit stops the fourth payment', () async {
    final w = await newWallet('Asha', 2000);
    final shop = Merchant('Canteen');
    await w.pay(shop.createBill(500), '1234');
    await w.pay(shop.createBill(500), '1234');
    expect(w.pay(shop.createBill(1), '1234'), throwsA(isA<PaymentError>()));
  });

  test('expired wallet is rejected by the shop', () async {
    final w = await newWallet();
    final shop = Merchant('Canteen');
    final qr = await w.pay(shop.createBill(10), '1234');
    now = () => DateTime.now().add(const Duration(days: 8));
    expect(shop.accept(serverPub, qr), throwsA(isA<PaymentError>()));
  });

  test('copied wallet is caught offline through a carried warning', () async {
    final ravi = await newWallet();
    final copy = clone(ravi);
    final priya = await newWallet('Priya');
    final a = Merchant('Canteen');
    final b = Merchant('Stationery');

    await a.accept(serverPub, await ravi.pay(a.createBill(400), '1234'));
    await a.accept(serverPub, await priya.pay(a.createBill(20), '1234')); // picks up warning
    await b.accept(serverPub, await priya.pay(b.createBill(20), '1234')); // delivers it

    final qr = await copy.pay(b.createBill(400), '1234');
    await expectLater(b.accept(serverPub, qr), throwsA(isA<PaymentError>()));
    expect(b.blocked.length, 1);
    expect(b.proofs.length, 1);
  });

  test('forged warning is ignored', () async {
    final ravi = await newWallet();
    final priya = await newWallet('Priya');
    final a = Merchant('Canteen');
    final qr1 = await ravi.pay(a.createBill(50), '1234');
    await a.accept(serverPub, qr1);
    final fake = jsonDecode(qr1) as Map<String, dynamic>;
    fake['pay']['d'] = (fake['pay']['d'] as String).replaceFirst('"amount":50', '"amount":60');
    final m = jsonDecode(await priya.pay(a.createBill(20), '1234'))
        as Map<String, dynamic>;
    m['digest'] = [fake];
    await a.accept(serverPub, jsonEncode(m));
    expect(a.blocked, isEmpty);
  });

  test('top-up raises balance and the wallet limit', () async {
    final w = await newWallet('Ravi', 100);
    final c = await signMsg(serverKey, {...w.certData, 'loaded': 300});
    await w.applyTopUp(serverPub, c, 200);
    expect(w.balance, 300);
    final shop = Merchant('Canteen');
    final qr = await w.pay(shop.createBill(250), '1234');
    expect(await shop.accept(serverPub, qr), 250);
  });

  test('top-up with a wrong amount is refused', () async {
    final w = await newWallet('Ravi', 100);
    final c = await signMsg(serverKey, {...w.certData, 'loaded': 301});
    expect(w.applyTopUp(serverPub, c, 200), throwsA(isA<PaymentError>()));
    expect(w.balance, 100);
  });

  test('shop state survives save and load', () async {
    final w = await newWallet();
    final shop = Merchant('Canteen');
    await shop.accept(serverPub, await w.pay(shop.createBill(50), '1234'));
    final again = Merchant.fromJson(
        jsonDecode(jsonEncode(shop.toJson())) as Map<String, dynamic>);
    expect(again.pending.length, 1);
    expect(again.evidence.length, 1);
  });
}

// ---- typed Bill ID (added in the UI refresh) --------------------------------
void billIdTests() {
  group('bill id', () {
    test('is 8 characters from the safe alphabet', () {
      for (var i = 0; i < 50; i++) {
        final id = billId();
        expect(id.length, 8);
        expect(RegExp(r'^[2-9A-HJKMNP-Z]{8}$').hasMatch(id), true, reason: id);
      }
    });
    test('typed bill ignores case, spaces and dashes', () {
      final id = billId();
      final typed = '${id.substring(0, 4).toLowerCase()} - ${id.substring(4)}';
      final bill = billFromTyped(' Canteen ', typed, '120');
      expect(bill, {'shop': 'Canteen', 'nonce': id, 'amount': 120});
    });
    test('bad input gives null', () {
      expect(billFromTyped('', 'ABCD-EFGH', '10'), null);
      expect(billFromTyped('Shop', 'ABC', '10'), null);
      expect(billFromTyped('Shop', 'ABCD-EFGH', '0'), null);
      expect(billFromTyped('Shop', 'ABCD-EFGH', '5000'), null);
    });
  });
}
