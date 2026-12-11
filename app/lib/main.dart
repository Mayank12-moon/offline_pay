import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'core.dart';
import 'i18n.dart';
import 'risk.dart';
import 'screens.dart';
import 'store.dart';
import 'ui.dart';
import 'voice.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadSettings();
  runApp(MaterialApp(
    title: 'Offline Pay',
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    themeMode: ThemeMode.system,
    home: const Home(),
  ));
}

Future<void> pickLanguage(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(tr('choose_lang'),
                    style: Theme.of(ctx).textTheme.titleLarge)),
            for (final l in languages)
              ListTile(
                  title: Text(l.name, style: const TextStyle(fontSize: 18)),
                  trailing: lang.value == l.code
                      ? const Icon(Icons.check_circle, color: kGreen)
                      : null,
                  onTap: () {
                    setLang(l.code);
                    Navigator.pop(ctx);
                  }),
          ]),
        ));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int index = 0;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
      valueListenable: lang,
      builder: (context, _, __) => Scaffold(
            appBar: AppBar(
              title: Row(children: [
                const BrandMark(size: 28),
                const SizedBox(width: 10),
                Text(tr('app_title'),
                    style: const TextStyle(
                        fontFamily: kSerif, fontWeight: FontWeight.w700, fontSize: 22)),
              ]),
              actions: [
                ValueListenableBuilder<bool>(
                    valueListenable: voiceOn,
                    builder: (context, on, _) => IconButton(
                        tooltip: tr('read_aloud'),
                        icon: Icon(on ? Icons.volume_up_outlined : Icons.volume_off_outlined),
                        onPressed: () {
                          if (on) stopSpeaking();
                          setVoice(!on);
                        })),
                IconButton(
                    tooltip: tr('choose_lang'),
                    icon: const Icon(Icons.translate),
                    onPressed: () => pickLanguage(context)),
                const SizedBox(width: 4),
              ],
            ),
            body: IndexedStack(
                index: index, children: [CustomerPage(), ShopPage(), AccountPage()]),
            bottomNavigationBar: NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => setState(() => index = i),
              destinations: [
                NavigationDestination(
                    icon: const Icon(Icons.qr_code_scanner_outlined),
                    selectedIcon: const Icon(Icons.qr_code_scanner),
                    label: tr('tab_pay')),
                NavigationDestination(
                    icon: const Icon(Icons.storefront_outlined),
                    selectedIcon: const Icon(Icons.storefront),
                    label: tr('tab_shop')),
                NavigationDestination(
                    icon: const Icon(Icons.person_outline),
                    selectedIcon: const Icon(Icons.person),
                    label: tr('tab_account')),
              ],
            ),
          ));
}

// ---- shared helpers ---------------------------------------------------------

class Conn {
  Conn(this.url, this.pub, this.token);
  final String url;
  final String pub;
  final String? token;
  List<int> get pubBytes => base64Decode(pub);
}

Future<Conn> needConn() async {
  final p = await SharedPreferences.getInstance();
  final url = p.getString('server_url');
  final pub = p.getString('server_pub');
  if (url == null || pub == null) {
    throw PaymentError(tr('need_server'));
  }
  return Conn(url, pub, p.getString('token'));
}

Future<Conn> needAuth() async {
  final c = await needConn();
  if (c.token == null) throw PaymentError(tr('need_login'));
  return c;
}

Future<String> accountName() async =>
    (await SharedPreferences.getInstance()).getString('account_name') ?? '';

void toast(BuildContext context, Object text) => ScaffoldMessenger.of(context)
    .showSnackBar(SnackBar(content: Text('$text')));

String message(Object e) => e is PaymentError ? e.message : 'Error: $e';

/// Plain-language reason for a failed payment, chosen from the raw error text.
String failureKey(String raw) {
  final m = raw.toLowerCase();
  if (m.contains('not enough balance')) return 'f_nomoney';
  if (m.contains('wrong pin') || m.contains('locked')) return 'f_pin';
  if (m.contains('expired')) return 'f_expired';
  if (m.contains('limit') || m.contains('amount must')) return 'f_limit';
  if (m.contains('blocked') || m.contains('double spend')) return 'f_blocked';
  if (m.contains('unknown or already paid') ||
      m.contains('does not match the bill') ||
      m.contains('not a payment qr') ||
      m.contains('invalid signature') ||
      m.contains('malformed') ||
      m.contains('not accepted')) {
    return 'f_bill';
  }
  return 'f_other';
}

/// What to do next, in the person's language, with a way to tell us.
Future<void> showFailure(BuildContext context, String raw) {
  HapticFeedback.heavyImpact();
  final text = tr(failureKey(raw));
  speak(text);
  return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
            icon: Icon(Icons.error_outline, color: clayOn(ctx), size: 36),
            title: Text(tr('f_title'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: kSerif, fontSize: 20)),
            content: Text(text, style: const TextStyle(height: 1.45)),
            actions: [
              TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    reportProblem(context);
                  },
                  child: Text(tr('btn_report'))),
              FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('OK')),
            ],
          ));
}

/// Send a short note to the human reviewers (stored on the server, privacy-checked there).
Future<void> reportProblem(BuildContext context) async {
  final v = await askFields(context, tr('btn_report'), [tr('report_label')],
      type: TextInputType.text);
  if (v == null || v[0].trim().isEmpty || !context.mounted) return;
  try {
    final conn = await needAuth();
    await callApi(conn.url, 'POST', '/report', {'text': v[0].trim()}, conn.token);
    if (context.mounted) toast(context, tr('report_sent'));
  } catch (_) {
    if (context.mounted) toast(context, tr('report_fail'));
  }
}

Widget simulatedNote() => SoftBanner(tr('sim_note'));

Future<String?> scan(BuildContext context) => Navigator.push<String>(
    context, MaterialPageRoute(builder: (_) => const ScanPage()));

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('scan_title'))),
        body: MobileScanner(onDetect: (capture) {
          final value =
              capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
          if (done || value == null) return;
          done = true;
          Navigator.pop(context, value);
        }),
      );
}

Widget qrBox(String data) => Center(
    child: Container(
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: kLine)),
        padding: const EdgeInsets.all(12),
        child: QrImageView(
            data: data,
            size: 300,
            backgroundColor: Colors.white,
            errorStateBuilder: (c, e) => SizedBox(
                width: 300, height: 100, child: Text(tr('qr_too_big'))))));

Future<List<String>?> askFields(
    BuildContext context, String title, List<String> labels,
    {List<bool> hidden = const [],
    TextInputType type = TextInputType.number,
    List<TextInputType>? types}) {
  final controllers = [for (final _ in labels) TextEditingController()];
  return showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
            title: Text(title),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < labels.length; i++)
                Padding(padding: const EdgeInsets.only(top: 8), child: TextField(
                    controller: controllers[i],
                    obscureText: i < hidden.length && hidden[i],
                    keyboardType: (types != null && i < types.length) ? types[i] : type,
                    autofocus: i == 0,
                    decoration: field(ctx, labels[i]))),
            ]),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr('cancel'))),
              FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
                  onPressed: () =>
                      Navigator.pop(ctx, [for (final c in controllers) c.text]),
                  child: Text(tr('ok'))),
            ],
          ));
}

/// A bill from a scanned QR (JSON text). Null if it is not a valid bill.
Map<String, dynamic>? parseBill(String qr) {
  try {
    final b = Map<String, dynamic>.from(jsonDecode(qr) as Map);
    if (b['amount'] is! int || b['shop'] is! String || b['nonce'] is! String) {
      return null;
    }
    return b;
  } catch (_) {
    return null;
  }
}

/// "status: message" lines from /sync, shown in the user's language.
String syncLine(String raw) {
  final i = raw.indexOf(': ');
  final st = i < 0 ? raw : raw.substring(0, i);
  final rest = i < 0 ? '' : raw.substring(i + 2);
  if (st == 'held') return tr('sync_held');
  if (st == 'settled') return tr('sync_settled', {'rest': rest});
  return raw;
}

// ---- customer ---------------------------------------------------------------

class CustomerPage extends StatefulWidget {
  const CustomerPage({super.key});
  @override
  State<CustomerPage> createState() => _CustomerPageState();
}

class _CustomerPageState extends State<CustomerPage> {
  Wallet? wallet;
  bool busy = true;
  final amount = TextEditingController(text: '500');
  final upi = TextEditingController();
  final pin = TextEditingController();

  @override
  void initState() {
    super.initState();
    loadWalletJson().then((saved) {
      if (!mounted) return;
      setState(() {
        if (saved != null) {
          wallet = Wallet.fromJson(jsonDecode(saved) as Map<String, dynamic>);
        }
        busy = false;
      });
    });
  }

  Future<void> save() async {
    await saveWalletJson(wallet == null ? null : jsonEncode(wallet!.toJson()));
  }

  Future<void> run(Future<void> Function() job, {bool failScreen = false}) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) {
        if (failScreen && e is PaymentError) {
          await showFailure(context, e.message);
        } else {
          toast(context, message(e));
        }
      }
    }
    await save(); // also keeps the wrong-PIN counter
    if (mounted) setState(() => busy = false);
  }

  Future<void> create() => run(() async {
        final conn = await needAuth();
        final owner = await accountName();
        final a = int.tryParse(amount.text);
        if (a == null || a < 1 || a > walletMax) {
          throw PaymentError(tr('amount_range', {'max': '$walletMax'}));
        }
        if (!RegExp(r'^\d{4,6}$').hasMatch(upi.text)) {
          throw PaymentError(tr('upi_hint'));
        }
        if (!RegExp(r'^\d{4,}$').hasMatch(pin.text)) {
          throw PaymentError(tr('wpin_hint'));
        }
        wallet = await Wallet.create(
            owner: owner,
            amount: a,
            pin: pin.text,
            register: (name, key, amt) async {
              final r = await callApi(
                  conn.url,
                  'POST',
                  '/wallet/create',
                  {'public_key': key, 'amount': amt, 'upi_pin': upi.text},
                  conn.token);
              return Map<String, dynamic>.from(r['cert'] as Map);
            });
        upi.clear();
        pin.clear();
      });

  Future<void> addMoney() async {
    final v = await askFields(
        context, tr('add_title'), [tr('amount_rs'), tr('upi_short')],
        hidden: [false, true]);
    if (v == null || !mounted) return;
    await run(() async {
      final conn = await needAuth();
      final a = int.tryParse(v[0]);
      if (a == null || a < 1 || a > walletMax) {
        throw PaymentError(tr('amount_range', {'max': '$walletMax'}));
      }
      final r = await callApi(
          conn.url,
          'POST',
          '/wallet/topup',
          {'cert': wallet!.cert, 'amount': a, 'upi_pin': v[1]},
          conn.token);
      await wallet!.applyTopUp(
          conn.pubBytes, Map<String, dynamic>.from(r['cert'] as Map), a);
      if (mounted) toast(context, tr('added', {'n': '$a'}));
    });
  }

  Future<void> renew() => run(() async {
        final conn = await needAuth();
        final r = await callApi(
            conn.url, 'POST', '/renew', {'cert': wallet!.cert}, conn.token);
        await wallet!.renewWith(
            conn.pubBytes, Map<String, dynamic>.from(r['cert'] as Map));
        if (mounted) toast(context, tr('renewed'));
      });

  /// Confirm, ask for the PIN, then pay. Shared by scanning and by typing a Bill ID.
  Future<void> payBill(Map<String, dynamic> bill) async {
    final question =
        tr('pay_q', {'n': '${bill['amount']}', 'shop': '${bill['shop']}'});
    speak(question);
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(question),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: Text(tr('cancel'))),
                FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(110, 46)),
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(tr('cont'))),
              ],
            ));
    if (ok != true || !mounted) return;
    final v = await askFields(context, tr('enter_pin'), [tr('pin')],
        hidden: [true]);
    if (v == null || !mounted) return;
    var paid = false;
    await run(() async {
      await wallet!.pay(bill, v[0]);
      paid = true;
    }, failScreen: true);
    if (paid && mounted) {
      speak(tr('paid_ok_line'));
      await celebrate(context, tr('paid_ok_title'), line: tr('paid_ok_line'));
    }
  }

  Future<void> payFlow() async {
    final qr = await scan(context);
    if (qr == null || !mounted) return;
    final bill = parseBill(qr);
    if (bill == null) {
      toast(context, tr('bad_bill'));
      return;
    }
    await payBill(bill);
  }

  /// No camera, or the QR will not scan: type the shop name, Bill ID and amount.
  Future<void> payById() async {
    final v = await askFields(
        context,
        tr('btn_bill_id'),
        [tr('bid_shop'), tr('bid_id'), tr('amount_rs')],
        types: const [TextInputType.text, TextInputType.text, TextInputType.number]);
    if (v == null || !mounted) return;
    final bill = billFromTyped(v[0], v[1], v[2]);
    if (bill == null) {
      toast(context, tr('bid_bad'));
      return;
    }
    await payBill(bill);
  }

  Future<void> copyPayment() async {
    await Clipboard.setData(ClipboardData(text: wallet!.lastPayment!));
    if (mounted) toast(context, tr('copied'));
  }

  Future<void> assisted() async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => AssistPage(
                wallet: wallet!,
                onChanged: () async {
                  await save();
                  if (mounted) setState(() {});
                })));
  }

  Future<void> reset() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(tr('del_title')),
              content: Text(tr('del_body')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: Text(tr('no'))),
                FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
                    onPressed: () =>
                        Navigator.pop(c, true),
                    child: Text(tr('delete'))),
              ],
            ));
    if (ok != true) return;
    await run(() async => wallet = null);
  }

  @override
  Widget build(BuildContext context) {
    if (busy) return const Center(child: CircularProgressIndicator());
    final w = wallet;
    if (w == null) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        simulatedNote(),
        const StallIllustration(),
        const SizedBox(height: 8),
        Text(tr('start_wallet'),
            style: TextStyle(
                fontFamily: kSerif,
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: greenOn(context))),
        const SizedBox(height: 6),
        Text(tr('create_intro'),
            style: TextStyle(height: 1.45, color: mutedColor(context))),
        const SizedBox(height: 18),
        TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            decoration: field(context, tr('amount_label', {'max': '$walletMax'}),
                icon: Icons.currency_rupee)),
        const SizedBox(height: 12),
        TextField(
            controller: upi,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: field(context, tr('upi_label'), icon: Icons.lock_outline)),
        const SizedBox(height: 12),
        TextField(
            controller: pin,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: field(context, tr('wpin_label'), icon: Icons.pin_outlined)),
        const SizedBox(height: 18),
        FilledButton(onPressed: create, child: Text(tr('btn_create'))),
      ]);
    }
    final expiry = DateTime.fromMillisecondsSinceEpoch(w.expires * 1000);
    final expired = nowSeconds() > w.expires;
    final date = tr('expires', {'d': '${expiry.day}-${expiry.month}-${expiry.year}'});
    final locked = w.failures >= pinAttempts;
    return ListView(padding: const EdgeInsets.all(16), children: [
      simulatedNote(),
      AmountHeader(
          label: '${w.certData['owner']}',
          amount: '₹ ${w.balance}',
          line: date + (expired ? '  ${tr('expired')}' : ''),
          warning: locked ? tr('locked') : null),
      BigButton(icon: Icons.qr_code_scanner, label: tr('btn_scan_pay'), onTap: payFlow),
      RowGroup([
        RowAction(
            icon: Icons.keyboard_alt_outlined, label: tr('btn_bill_id'), onTap: payById),
        RowAction(icon: Icons.support_agent, label: tr('btn_assist'), onTap: assisted),
        RowAction(icon: Icons.add_card_outlined, label: tr('btn_add'), onTap: addMoney),
        RowAction(icon: Icons.autorenew, label: tr('btn_renew'), onTap: renew),
      ]),
      if (w.lastPayment != null)
        AppCard(
            child: Column(children: [
          Text(tr('show_shop'), style: const TextStyle(height: 1.4)),
          const SizedBox(height: 12),
          qrBox(w.lastPayment!),
          const SizedBox(height: 8),
          TextButton.icon(
              onPressed: copyPayment,
              icon: const Icon(Icons.copy, size: 18),
              label: Text(tr('btn_copy_pay'))),
        ])),
      Center(
          child: TextButton(
              onPressed: reset,
              style: TextButton.styleFrom(foregroundColor: mutedColor(context)),
              child: Text(tr('btn_delete_wallet')))),
    ]);
  }
}

// ---- shop -------------------------------------------------------------------

class ShopPage extends StatefulWidget {
  const ShopPage({super.key});
  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage> {
  Merchant shop = Merchant('Canteen');
  final name = TextEditingController(text: 'Canteen');
  final amount = TextEditingController();
  Map<String, dynamic>? bill;
  List<String> syncLog = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final saved = p.getString('shop');
      if (saved == null || !mounted) return;
      setState(() {
        shop = Merchant.fromJson(jsonDecode(saved) as Map<String, dynamic>);
        name.text = shop.name;
      });
    });
  }

  Future<void> save() async => (await SharedPreferences.getInstance())
      .setString('shop', jsonEncode(shop.toJson()));

  Future<void> run(Future<void> Function() job, {bool failScreen = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) {
        if (failScreen && e is PaymentError) {
          await showFailure(context, e.message);
        } else {
          toast(context, message(e));
        }
      }
    }
    await save();
    if (mounted) setState(() => busy = false);
  }

  void createBill() {
    final trimmed = name.text.trim();
    if (trimmed.isEmpty) {
      toast(context, tr('enter_shop'));
      return;
    }
    final value = int.tryParse(amount.text);
    if (value == null || value < 1 || value > perPaymentLimit) {
      toast(context, tr('enter_range', {'max': '$perPaymentLimit'}));
      return;
    }
    shop.name = trimmed;
    setState(() => bill = shop.createBill(value));
    save();
  }

  /// Offline warning from the same small model the server uses. It only warns:
  /// the shop owner decides, and the server's human reviewers decide later.
  Future<bool> riskCheck(Checked c) async {
    final d = c.data;
    final r = scoreRisk(d['amount'] as int, c.cert['loaded'] as int,
        d['day_spent'] as int, d['total_spent'] as int, d['seq'] as int);
    if (!r.review) return true;
    final why = r.reasons.map((x) => tr('r_$x')).join(', ');
    final text = tr('risk_body', {'why': why});
    speak(text);
    if (!mounted) return false;
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(tr('risk_title')),
              content: Text(text),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(tr('no'))),
                FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
                    onPressed: () =>
                        Navigator.pop(ctx, true),
                    child: Text(tr('yes'))),
              ],
            ));
    return ok == true;
  }

  /// Check a customer's payment (from a scanned QR or a pasted code) and keep it.
  Future<void> process(Conn conn, String qr) async {
    int? got;
    await run(() async {
      got = await shop.accept(conn.pubBytes, qr, confirm: riskCheck);
      bill = null; // each bill can be paid once
    }, failScreen: true);
    final paid = got;
    if (paid != null && mounted) {
      speak(tr('received_say', {'n': '$paid'}));
      await celebrate(context, tr('verified', {'n': '$paid'}));
    }
  }

  Future<void> receive() async {
    Conn conn;
    try {
      conn = await needConn();
    } catch (e) {
      if (mounted) toast(context, message(e));
      return;
    }
    if (!mounted) return;
    final qr = await scan(context);
    if (qr == null || !mounted) return;
    await process(conn, qr);
  }

  /// When the camera cannot read the customer's QR: paste the payment code instead.
  Future<void> receivePasted() async {
    Conn conn;
    try {
      conn = await needConn();
    } catch (e) {
      if (mounted) toast(context, message(e));
      return;
    }
    if (!mounted) return;
    final v = await askFields(context, tr('btn_paste_pay'), [tr('paste_pay_label')],
        type: TextInputType.text);
    if (v == null || !mounted) return;
    await process(conn, v[0].trim());
  }

  Future<void> copyBillId() async {
    final id = bill?['nonce'] as String?;
    if (id == null) return;
    await Clipboard.setData(ClipboardData(text: id));
    if (mounted) toast(context, tr('copied'));
  }

  Future<void> syncNow() => run(() async {
        final conn = await needAuth();
        final out = await shop.sync(
            (body) => callApi(conn.url, 'POST', '/sync', body, conn.token));
        syncLog = out.isEmpty ? [tr('nothing_sync')] : out.map(syncLine).toList();
      });

  Future<void> withdraw() => run(() async {
        final conn = await needAuth();
        final r = await callApi(
            conn.url, 'POST', '/payout', {'shop': shop.name}, conn.token);
        syncLog = [
          tr('paid_out', {'n': '${r['amount']}', 'b': '${r['bank_balance']}'})
        ];
      });

  @override
  Widget build(BuildContext context) {
    final b = bill;
    final today = shop.todaySummary();
    return ListView(padding: const EdgeInsets.all(16), children: [
      simulatedNote(),
      AmountHeader(
          label: '${shop.name} · ${tr('today_label')}',
          amount: '₹ ${today.$2}',
          line: tr('today_line', {'n': '${today.$1}', 'w': '${shop.pending.length}'})),
      AppCard(
          child: Column(children: [
        TextField(
            controller: name,
            decoration: field(context, tr('shop_name'), icon: Icons.storefront_outlined)),
        const SizedBox(height: 12),
        TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            decoration: field(context, tr('bill_amount'), icon: Icons.currency_rupee)),
        const SizedBox(height: 14),
        FilledButton.icon(
            onPressed: createBill,
            icon: const Icon(Icons.qr_code_2),
            label: Text(tr('btn_show_bill'))),
      ])),
      if (b != null)
        AppCard(
            child: Column(children: [
          qrBox(jsonEncode(b)),
          const SizedBox(height: 14),
          Text(tr('bill_id_label'),
              style: Theme.of(context).textTheme.labelLarge),
          SelectableText(formatBillId('${b['nonce']}'),
              style: const TextStyle(
                  fontFamily: kSerif, fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: 3)),
          Text('${b['shop']}  |  ₹ ${b['amount']}'),
          TextButton.icon(
              onPressed: copyBillId,
              icon: const Icon(Icons.copy, size: 18),
              label: Text(tr('btn_copy_id'))),
          Text(tr('bid_help'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, height: 1.4)),
          const SizedBox(height: 14),
          FilledButton.icon(
              onPressed: receive,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(tr('btn_scan_customer'))),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: receivePasted,
              icon: const Icon(Icons.content_paste),
              label: Text(tr('btn_paste_pay'))),
        ])),
      AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill(tr('waiting', {'n': '${shop.pending.length}'})),
          Pill(tr('blocked_known', {'n': '${shop.blocked.length}'})),
        ]),
        const SizedBox(height: 14),
        FilledButton.icon(
            onPressed: syncNow,
            icon: const Icon(Icons.sync),
            label: Text(tr('btn_sync'))),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: withdraw,
            icon: const Icon(Icons.account_balance_outlined),
            label: Text(tr('btn_payout'))),
        for (final line in syncLog)
          Padding(padding: const EdgeInsets.only(top: 10), child: Text(line)),
      ])),
      if (shop.sales.isNotEmpty) ...[
        SectionTitle(tr('sales')),
        AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              for (final s in shop.sales.reversed)
                ListTile(
                    dense: true,
                    leading: Icon(Icons.check_circle_outline, color: greenOn(context)),
                    title: Text(s)),
            ])),
      ],
    ]);
  }
}

// ---- account ----------------------------------------------------------------

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final url = TextEditingController(text: 'http://192.168.1.2:8000');
  final name = TextEditingController();
  final phone = TextEditingController();
  final password = TextEditingController();
  final upi = TextEditingController();
  String statusKey = 'st_not_connected';
  String serverKey = '';
  String? token;
  String? account;
  Map<String, dynamic>? bank;
  bool busy = false;
  bool consentPay = false;
  bool consentFraud = false; // optional, off until the person chooses

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        url.text = p.getString('server_url') ?? url.text;
        token = p.getString('token');
        account = p.getString('account_name');
        if (p.getString('server_pub') != null) statusKey = 'st_earlier';
      });
      if (token != null) refresh(quiet: true);
    });
  }

  Future<void> guard(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) toast(context, message(e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> connect() => guard(() async {
        final base = url.text.trim();
        final r = await callApi(base, 'GET', '/info');
        final pub = r['public_key'] as String;
        final p = await SharedPreferences.getInstance();
        if (p.getString('server_pub') != pub) {
          await p.remove('token');
          await p.remove('account_name');
          token = null;
          account = null;
          bank = null;
        }
        await p.setString('server_url', base);
        await p.setString('server_pub', pub);
        setState(() {
          statusKey = 'st_connected';
          serverKey = pub.substring(0, 8);
        });
      });

  Future<void> enter(String path, Map<String, dynamic> body) => guard(() async {
        final conn = await needConn();
        final r = await callApi(conn.url, 'POST', path, body);
        final p = await SharedPreferences.getInstance();
        await p.setString('token', r['token'] as String);
        await p.setString('account_name', r['name'] as String);
        token = r['token'] as String;
        account = r['name'] as String;
        password.clear();
        upi.clear();
        await load();
      });

  Future<void> signup() async {
    if (!consentPay) {
      toast(context, tr('need_consent'));
      return;
    }
    await enter('/signup', {
      'name': name.text,
      'phone': phone.text.trim(),
      'password': password.text,
      'upi_pin': upi.text,
      'consent_payments': consentPay,
      'consent_fraud_check': consentFraud,
    });
  }

  Future<void> load() async {
    final conn = await needAuth();
    final r = await callApi(conn.url, 'GET', '/bank', null, conn.token);
    if (mounted) setState(() => bank = r);
  }

  Future<void> refresh({bool quiet = false}) async {
    if (quiet) {
      try {
        await load();
      } catch (_) {}
    } else {
      await guard(load);
    }
  }

  Future<void> logout() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('token');
    await p.remove('account_name');
    setState(() {
      token = null;
      account = null;
      bank = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = <Widget>[
      simulatedNote(),
      AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('sec_server'), style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(tr('server_addr'), style: const TextStyle(fontSize: 12.5)),
        const SizedBox(height: 10),
        TextField(
            controller: url,
            keyboardType: TextInputType.url,
            decoration: field(context, 'http://...', icon: Icons.dns_outlined)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: Pill(statusKey == 'st_connected'
                  ? tr('st_connected', {'k': serverKey})
                  : tr(statusKey))),
          const SizedBox(width: 10),
          FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(110, 46)),
              onPressed: connect,
              child: Text(tr('btn_connect'))),
        ]),
      ])),
    ];
    if (token == null) {
      list.add(AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('open_account'), style: const TextStyle(height: 1.4)),
        const SizedBox(height: 14),
        TextField(
            controller: name,
            decoration: field(context, tr('name_label'), icon: Icons.badge_outlined)),
        const SizedBox(height: 12),
        TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration: field(context, tr('phone_label'), icon: Icons.phone_outlined)),
        const SizedBox(height: 12),
        TextField(
            controller: password,
            obscureText: true,
            decoration: field(context, tr('password_label'), icon: Icons.lock_outline)),
        const SizedBox(height: 12),
        TextField(
            controller: upi,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: field(context, tr('upi_signup'), icon: Icons.pin_outlined)),
        const SizedBox(height: 6),
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: consentPay,
            onChanged: (v) => setState(() => consentPay = v ?? false),
            title: Text(tr('c_payments'), style: const TextStyle(fontSize: 13))),
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: consentFraud,
            onChanged: (v) => setState(() => consentFraud = v ?? false),
            title: Text(tr('c_fraud'), style: const TextStyle(fontSize: 13))),
        const SizedBox(height: 10),
        FilledButton(onPressed: signup, child: Text(tr('btn_signup'))),
        const SizedBox(height: 8),
        OutlinedButton(
            onPressed: () => enter('/login',
                {'phone': phone.text.trim(), 'password': password.text}),
            child: Text(tr('btn_login'))),
      ])));
    } else {
      final b = bank;
      final who = (account ?? '').trim();
      list.addAll([
        AppCard(
            child: Column(children: [
          Row(children: [
            CircleAvatar(
                radius: 24,
                backgroundColor: kGreen,
                child: Text(who.isEmpty ? '?' : who.substring(0, 1).toUpperCase(),
                    style: const TextStyle(color: Colors.white, fontSize: 20))),
            const SizedBox(width: 14),
            Expanded(
                child: Text(tr('signed_in', {'name': who}),
                    style: Theme.of(context).textTheme.titleMedium)),
          ]),
          if (b != null) ...[
            const SizedBox(height: 14),
            Align(
                alignment: Alignment.centerLeft,
                child: Text(tr('bank_balance', {'n': '${b['bank_balance']}'}),
                    style: Theme.of(context).textTheme.titleLarge)),
          ],
          const SizedBox(height: 10),
          Row(children: [
            TextButton.icon(
                onPressed: () => refresh(),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(tr('btn_refresh'))),
            const Spacer(),
            TextButton.icon(
                onPressed: logout,
                icon: const Icon(Icons.logout, size: 18),
                label: Text(tr('btn_logout'))),
          ]),
        ])),
        RowGroup([
          RowAction(
              icon: Icons.fact_check_outlined,
              label: tr('btn_reviews'),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const ReviewsPage()))),
          RowAction(
              icon: Icons.privacy_tip_outlined,
              label: tr('btn_privacy'),
              onTap: () async {
                final gone = await Navigator.push<bool>(context,
                    MaterialPageRoute(builder: (_) => const PrivacyPage()));
                if (gone == true) await logout();
              }),
          RowAction(
              icon: Icons.flag_outlined,
              label: tr('btn_report'),
              onTap: () => reportProblem(context)),
        ]),
        if (b != null && (b['transactions'] as List).isNotEmpty) ...[
          SectionTitle(tr('recent')),
          AppCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(children: [
                for (final t in b['transactions'] as List)
                  ListTile(
                      dense: true,
                      title: Text('${t['text']}'),
                      trailing: Text(
                          '${(t['amount'] as int) > 0 ? '+' : ''}${t['amount']}',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: (t['amount'] as int) > 0
                                  ? greenOn(context)
                                  : clayOn(context)))),
              ])),
        ],
      ]);
    }
    if (busy) list.insert(0, const LinearProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: list);
  }
}
