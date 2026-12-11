// Offline Pay core logic. PROTOTYPE, play money only.
import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

const perPaymentLimit = 500;
const dailyLimit = 1000;
const walletMax = 2000;
const digestSize = 1; // payments carried between shops (QR size limit)
const pinAttempts = 3;
int kdfIterations = 20000; // tests lower this
DateTime Function() now = DateTime.now; // tests replace this

final _ed = Ed25519();

class PaymentError implements Exception {
  PaymentError(this.message);
  final String message;
  @override
  String toString() => message;
}

int nowSeconds() => now().millisecondsSinceEpoch ~/ 1000;

String today() {
  final n = now();
  return '${n.year.toString().padLeft(4, '0')}-'
      '${n.month.toString().padLeft(2, '0')}-'
      '${n.day.toString().padLeft(2, '0')}';
}

String b64(List<int> bytes) => base64Encode(bytes);

String randomId() {
  final r = Random.secure();
  return base64UrlEncode(List.generate(9, (_) => r.nextInt(256)));
}

// Short Bill ID that a customer can type when the camera or QR does not work.
// No I, L, O, 0 or 1, so it is hard to misread.
const _idAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';

String billId() {
  final r = Random.secure();
  return String.fromCharCodes(
      List.generate(8, (_) => _idAlphabet.codeUnitAt(r.nextInt(_idAlphabet.length))));
}

String normalizeBillId(String s) =>
    s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

String formatBillId(String id) =>
    id.length == 8 ? '${id.substring(0, 4)}-${id.substring(4)}' : id;

/// Bill made from what a customer typed: shop name, Bill ID and amount.
/// Returns null when something is clearly wrong.
Map<String, dynamic>? billFromTyped(String shop, String id, String amount) {
  final name = shop.trim();
  final nonce = normalizeBillId(id);
  final a = int.tryParse(amount.trim());
  if (name.isEmpty || nonce.length != 8 || a == null || a < 1 || a > perPaymentLimit) {
    return null;
  }
  return {'shop': name, 'nonce': nonce, 'amount': a};
}

void checkAmount(dynamic amount, int limit) {
  if (amount is! int || amount < 1 || amount > limit) {
    throw PaymentError('Amount must be from 1 to $limit');
  }
}

Future<Map<String, dynamic>> signMsg(
    SimpleKeyPair key, Map<String, dynamic> data) async {
  final text = jsonEncode(data);
  final sig = await _ed.sign(utf8.encode(text), keyPair: key);
  return {'d': text, 's': b64(sig.bytes)};
}

Future<Map<String, dynamic>> verifyMsg(
    List<int> publicKey, dynamic message) async {
  try {
    final text = message['d'] as String;
    final ok = await _ed.verify(utf8.encode(text),
        signature: Signature(base64Decode(message['s'] as String),
            publicKey:
                SimplePublicKey(publicKey, type: KeyPairType.ed25519)));
    if (ok) {
      final data = jsonDecode(text);
      if (data is Map<String, dynamic>) return data;
    }
  } catch (_) {}
  throw PaymentError('Invalid signature or damaged QR');
}

class Checked {
  Checked(this.data, this.cert);
  final Map<String, dynamic> data;
  final Map<String, dynamic> cert;
}

/// Checks that need no internet.
Future<Checked> checkPayment(List<int> serverPub, dynamic p) async {
  try {
    final cert = await verifyMsg(serverPub, p['cert']);
    final data = await verifyMsg(base64Decode(cert['key'] as String), p['pay']);
    final amount = data['amount'];
    checkAmount(amount, perPaymentLimit);
    if (data['wallet'] != cert['wallet']) {
      throw PaymentError('Wallet does not match certificate');
    }
    final total = data['total_spent'];
    if (data['seq'] is! int ||
        total is! int ||
        total < amount ||
        total > (cert['loaded'] as int)) {
      throw PaymentError('Spends more than was loaded');
    }
    final dayTotal = data['day_spent'];
    if (dayTotal is! int || dayTotal < amount || dayTotal > dailyLimit) {
      throw PaymentError('Over the daily offline limit');
    }
    if (data['day'] is! String) throw PaymentError('Malformed payment');
    return Checked(data, cert);
  } on PaymentError {
    rethrow;
  } catch (_) {
    throw PaymentError('Malformed payment');
  }
}

Map<String, dynamic> strip(dynamic p) => {'cert': p['cert'], 'pay': p['pay']};

// ---- PIN protected key storage --------------------------------------------

Future<SecretKey> _pinKey(String pin, List<int> salt, int iterations) =>
    Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
        .deriveKeyFromPassword(password: pin, nonce: salt);

Future<Map<String, dynamic>> lockSeed(List<int> seed, String pin) async {
  final r = Random.secure();
  final salt = List<int>.generate(16, (_) => r.nextInt(256));
  final box = await AesGcm.with256bits()
      .encrypt(seed, secretKey: await _pinKey(pin, salt, kdfIterations));
  return {
    'salt': b64(salt),
    'nonce': b64(box.nonce),
    'ct': b64(box.cipherText),
    'mac': b64(box.mac.bytes),
    'iter': kdfIterations,
  };
}

/// Throws if the PIN is wrong.
Future<List<int>> unlockSeed(Map<String, dynamic> v, String pin) async {
  final key = await _pinKey(
      pin, base64Decode(v['salt']), v['iter'] as int);
  final box = SecretBox(base64Decode(v['ct']),
      nonce: base64Decode(v['nonce']), mac: Mac(base64Decode(v['mac'])));
  return AesGcm.with256bits().decrypt(box, secretKey: key);
}

// ---- Customer wallet --------------------------------------------------------

class Wallet {
  Wallet({required this.cert, required this.vault, required this.balance});

  Map<String, dynamic> cert;
  final Map<String, dynamic> vault;
  int balance;
  int seq = 0;
  String lastHash = '';
  String day = '';
  int daySpent = 0;
  int failures = 0;
  List<dynamic> carried = [];
  String? lastPayment;

  Map<String, dynamic> get certData =>
      jsonDecode(cert['d'] as String) as Map<String, dynamic>;
  String get id => certData['wallet'] as String;
  int get loaded => certData['loaded'] as int;
  int get expires => certData['expires'] as int;

  static Future<Wallet> create({
    required String owner,
    required int amount,
    required String pin,
    required Future<Map<String, dynamic>> Function(
            String owner, String publicKey, int amount)
        register,
  }) async {
    checkAmount(amount, walletMax);
    final r = Random.secure();
    final seed = List<int>.generate(32, (_) => r.nextInt(256));
    final pub = await (await _ed.newKeyPairFromSeed(seed)).extractPublicKey();
    final cert = await register(owner, b64(pub.bytes), amount);
    final data = jsonDecode(cert['d'] as String) as Map<String, dynamic>;
    return Wallet(
        cert: cert,
        vault: await lockSeed(seed, pin),
        balance: data['loaded'] as int);
  }

  Future<void> renewWith(List<int> serverPub, Map<String, dynamic> c) async {
    final fresh = await verifyMsg(serverPub, c);
    final old = certData;
    if (fresh['wallet'] != old['wallet'] || fresh['key'] != old['key']) {
      throw PaymentError('Server sent a different wallet');
    }
    cert = c;
  }

  /// Applies a server-signed certificate that raises the loaded amount.
  Future<void> applyTopUp(
      List<int> serverPub, Map<String, dynamic> c, int amount) async {
    final fresh = await verifyMsg(serverPub, c);
    final old = certData;
    if (fresh['wallet'] != old['wallet'] || fresh['key'] != old['key']) {
      throw PaymentError('Server sent a different wallet');
    }
    if (fresh['loaded'] != (old['loaded'] as int) + amount) {
      throw PaymentError('Server sent a different amount');
    }
    cert = c;
    balance += amount;
  }

  /// Returns the payment QR text. State changes only after a correct PIN.
  Future<String> pay(Map<String, dynamic> bill, String pin) async {
    final amount = bill['amount'];
    checkAmount(amount, perPaymentLimit);
    final a = amount as int;
    if (nowSeconds() > expires) {
      throw PaymentError('Wallet expired. Renew it online first');
    }
    if (a > balance) throw PaymentError('Not enough balance');
    final t = today();
    final spentToday = day == t ? daySpent : 0;
    if (spentToday + a > dailyLimit) {
      throw PaymentError('Daily offline limit reached');
    }
    if (failures >= pinAttempts) {
      throw PaymentError('Wallet locked after too many wrong PINs');
    }
    List<int> seed;
    try {
      seed = await unlockSeed(vault, pin);
    } catch (_) {
      failures += 1;
      throw PaymentError('Wrong PIN (${pinAttempts - failures} tries left)');
    }
    failures = 0;
    final key = await _ed.newKeyPairFromSeed(seed);
    final spentTotal = loaded - balance + a;
    final signed = await signMsg(key, {
      'wallet': id,
      'seq': seq + 1,
      'previous': lastHash,
      'shop': bill['shop'],
      'nonce': bill['nonce'],
      'amount': a,
      'day': t,
      'day_spent': spentToday + a,
      'total_spent': spentTotal,
    });
    balance -= a;
    seq += 1;
    day = t;
    daySpent = spentToday + a;
    lastHash = b64((await Sha256().hash(utf8.encode(signed['d']))).bytes);
    final digest = carried;
    final fromShop = bill['digest'];
    carried = fromShop is List ? List<dynamic>.from(fromShop.take(digestSize)) : [];
    return lastPayment =
        jsonEncode({'cert': cert, 'pay': signed, 'digest': digest});
  }

  Map<String, dynamic> toJson() => {
        'cert': cert,
        'vault': vault,
        'balance': balance,
        'seq': seq,
        'lastHash': lastHash,
        'day': day,
        'daySpent': daySpent,
        'failures': failures,
        'carried': carried,
        'last': lastPayment,
      };

  static Wallet fromJson(Map<String, dynamic> j) {
    final w = Wallet(
        cert: Map<String, dynamic>.from(j['cert'] as Map),
        vault: Map<String, dynamic>.from(j['vault'] as Map),
        balance: j['balance'] as int);
    w.seq = j['seq'] as int;
    w.lastHash = j['lastHash'] as String;
    w.day = j['day'] as String;
    w.daySpent = j['daySpent'] as int;
    w.failures = j['failures'] as int;
    w.carried = List<dynamic>.from(j['carried'] as List);
    w.lastPayment = j['last'] as String?;
    return w;
  }
}

// ---- Shop -----------------------------------------------------------------

class Merchant {
  Merchant(this.name);

  String name;
  Map<String, dynamic> bills = {};
  List<String> pending = [];
  List<dynamic> evidence = [];
  List<dynamic> proofs = [];
  Set<String> blocked = {};
  List<String> sales = [];
  List<dynamic> ledger = []; // [seconds, amount] of accepted payments, for the daily summary

  /// (payments, rupees) accepted today on this phone.
  (int, int) todaySummary() {
    final nowT = now();
    var n = 0, total = 0;
    for (final e in ledger) {
      final t = DateTime.fromMillisecondsSinceEpoch((e[0] as int) * 1000);
      if (t.year == nowT.year && t.month == nowT.month && t.day == nowT.day) {
        n += 1;
        total += e[1] as int;
      }
    }
    return (n, total);
  }

  /// Bill QR content, carrying the latest payment this shop knows about.
  Map<String, dynamic> createBill(int amount) {
    checkAmount(amount, perPaymentLimit);
    final bill = {'shop': name, 'nonce': billId(), 'amount': amount};
    bills[bill['nonce'] as String] = bill;
    return {
      ...bill,
      'digest': evidence.isEmpty
          ? []
          : evidence.sublist(max(0, evidence.length - digestSize)),
    };
  }

  /// Stores a genuine payment. True if it proves a double spend.
  Future<bool> learn(List<int> serverPub, dynamic payment) async {
    final c = await checkPayment(serverPub, payment);
    final text = payment['pay']['d'] as String;
    for (final old in evidence) {
      final seen = jsonDecode(old['pay']['d'] as String) as Map<String, dynamic>;
      if (seen['wallet'] == c.data['wallet'] && seen['seq'] == c.data['seq']) {
        if (old['pay']['d'] == text) return false;
        if (blocked.add(c.data['wallet'] as String)) {
          proofs.add([old, strip(payment)]);
        }
        return true;
      }
    }
    evidence.add(strip(payment));
    if (evidence.length > 50) evidence.removeAt(0);
    return false;
  }

  /// Verifies a customer payment QR offline. Returns the amount.
  Future<int> accept(List<int> serverPub, String qr,
      {Future<bool> Function(Checked c)? confirm}) async {
    dynamic p;
    try {
      p = jsonDecode(qr);
      p['cert'];
      p['pay'];
    } catch (_) {
      throw PaymentError('This is not a payment QR');
    }
    final digest = p['digest'];
    if (digest is List) {
      for (final e in digest.take(digestSize)) {
        try {
          await learn(serverPub, e);
        } catch (_) {} // ignore forged or damaged warnings
      }
    }
    final c = await checkPayment(serverPub, p);
    if (nowSeconds() > (c.cert['expires'] as int)) {
      throw PaymentError('Wallet expired, renew it online');
    }
    if (c.data['day'] != today()) {
      throw PaymentError('Payment date is not today');
    }
    final bill = bills[c.data['nonce']];
    if (bill == null) throw PaymentError('Unknown or already paid bill');
    if (c.data['shop'] != name || c.data['amount'] != bill['amount']) {
      throw PaymentError('Payment does not match the bill');
    }
    if (blocked.contains(c.data['wallet'])) {
      throw PaymentError('This wallet is blocked');
    }
    if (await learn(serverPub, p)) {
      throw PaymentError('Double spend detected offline. Wallet blocked');
    }
    if (confirm != null && !await confirm(c)) {
      throw PaymentError('Payment not accepted by the shop');
    }
    bills.remove(c.data['nonce']);
    pending.add(jsonEncode(strip(p)));
    final amount = c.data['amount'] as int;
    sales.add('Rs $amount from ${c.cert['owner']}');
    ledger.add([nowSeconds(), amount]);
    if (ledger.length > 500) ledger.removeAt(0);
    return amount;
  }

  /// [post] sends the body to the server's /sync and returns its answer.
  Future<List<String>> sync(
      Future<Map<String, dynamic>> Function(Map<String, dynamic> body) post) async {
    final res = await post({
      'shop': name,
      'payments': pending.map(jsonDecode).toList(),
      'proofs': proofs,
    });
    final results = (res['results'] as List)
        .map((r) => '${r['status']}: ${r['message']}')
        .toList();
    pending = [];
    proofs = [];
    blocked = Set<String>.from(res['blocked'] as List);
    return results;
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'bills': bills,
        'pending': pending,
        'evidence': evidence,
        'proofs': proofs,
        'blocked': blocked.toList(),
        'sales': sales,
        'ledger': ledger,
      };

  static Merchant fromJson(Map<String, dynamic> j) {
    final m = Merchant(j['name'] as String);
    m.bills = Map<String, dynamic>.from(j['bills'] as Map);
    m.pending = List<String>.from(j['pending'] as List);
    m.evidence = List<dynamic>.from(j['evidence'] as List);
    m.proofs = List<dynamic>.from(j['proofs'] as List);
    m.blocked = Set<String>.from(j['blocked'] as List);
    m.sales = List<String>.from(j['sales'] as List);
    m.ledger = List<dynamic>.from((j['ledger'] as List?) ?? const []);
    return m;
  }
}
