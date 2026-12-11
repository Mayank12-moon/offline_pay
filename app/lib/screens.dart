// Assisted payment, privacy and data screens, and "my payment reviews".
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'core.dart';
import 'i18n.dart';
import 'main.dart';
import 'ui.dart';
import 'voice.dart';

// ---- assisted payment -------------------------------------------------------
// For someone who cannot read well or is new to phones. A helper may stand next
// to them, the bill is read aloud, and the PIN is always typed by the person.
// The helper's name is kept only on this phone, and the person can see it.

class AssistPage extends StatefulWidget {
  const AssistPage({super.key, required this.wallet, required this.onChanged});
  final Wallet wallet;
  final Future<void> Function() onChanged;
  @override
  State<AssistPage> createState() => _AssistPageState();
}

class _AssistPageState extends State<AssistPage> {
  final helper = TextEditingController();
  bool agreed = false;
  Map<String, dynamic>? bill;
  bool paid = false;
  bool busy = false;

  String get question =>
      tr('pay_q', {'n': '${bill!['amount']}', 'shop': '${bill!['shop']}'});

  bool helperOk() {
    if (helper.text.trim().isNotEmpty && !agreed) {
      toast(context, tr('a_need_agree'));
      return false;
    }
    return true;
  }

  void setBill(String? qr) {
    if (qr == null) return;
    final b = parseBill(qr);
    if (b == null) {
      toast(context, tr('bad_bill'));
      return;
    }
    setState(() => bill = b);
    speak(question);
  }

  Future<void> scanBill() async {
    if (!helperOk()) return;
    final qr = await scan(context);
    if (!mounted) return;
    setBill(qr);
  }

  Future<void> typeBill() async {
    if (!helperOk()) return;
    final v = await askFields(
        context,
        tr('btn_bill_id'),
        [tr('bid_shop'), tr('bid_id'), tr('amount_rs')],
        types: const [TextInputType.text, TextInputType.text, TextInputType.number]);
    if (v == null || !mounted) return;
    final b = billFromTyped(v[0], v[1], v[2]);
    if (b == null) {
      toast(context, tr('bid_bad'));
      return;
    }
    setState(() => bill = b);
    speak(question);
  }

  Future<void> logHelper(int amount, String shop) async {
    final who = helper.text.trim();
    if (who.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    final log = (jsonDecode(p.getString('helper_log') ?? '[]') as List).toList();
    log.add({
      'ts': DateTime.now().toIso8601String().substring(0, 16),
      'helper': who,
      'amount': amount,
      'shop': shop,
    });
    await p.setString('helper_log', jsonEncode(log));
  }

  Future<void> pay() async {
    speak(tr('a_pin'));
    final v = await askFields(context, tr('a_pin'), [tr('pin')], hidden: [true]);
    if (v == null || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.wallet.pay(bill!, v[0]);
      await logHelper(bill!['amount'] as int, bill!['shop'] as String);
      paid = true;
      speak(tr('a_done'));
    } catch (e) {
      if (mounted) toast(context, message(e));
    }
    await widget.onChanged(); // saves the wallet, also after a wrong PIN
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.wallet;
    final children = <Widget>[];
    if (paid) {
      children.addAll([
        Text(tr('a_done'), style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        if (w.lastPayment != null) qrBox(w.lastPayment!),
        const SizedBox(height: 12),
        FilledButton(
            onPressed: () => Navigator.pop(context), child: Text(tr('ok'))),
      ]);
    } else if (bill == null) {
      children.addAll([
        TextField(
            controller: helper,
            onChanged: (_) => setState(() {}),
            decoration: field(context, tr('a_who'), icon: Icons.person_outline)),
        if (helper.text.trim().isNotEmpty)
          CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: agreed,
              onChanged: (v) => setState(() => agreed = v ?? false),
              title: Text(tr('a_agree', {'name': helper.text.trim()}))),
        const SizedBox(height: 12),
        FilledButton.icon(
            onPressed: scanBill,
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(tr('a_scan'))),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: typeBill,
            icon: const Icon(Icons.keyboard_alt_outlined),
            label: Text(tr('btn_bill_id'))),
      ]);
    } else {
      children.addAll([
        AppCard(
            child: Text(question,
                style: Theme.of(context).textTheme.headlineSmall)),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: () => speak(question),
            icon: const Icon(Icons.volume_up),
            label: Text(tr('a_repeat'))),
        const SizedBox(height: 12),
        if (busy)
          const Center(child: CircularProgressIndicator())
        else
          FilledButton(onPressed: pay, child: Text(tr('cont'))),
        TextButton(
            onPressed: () => setState(() => bill = null),
            child: Text(tr('cancel'))),
      ]);
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('a_title'))),
      body: ListView(padding: const EdgeInsets.all(20), children: children),
    );
  }
}

// ---- privacy and data -------------------------------------------------------

const _consentText = {'payments': 'c_payments', 'fraud_check': 'c_fraud'};

class PrivacyPage extends StatefulWidget {
  const PrivacyPage({super.key});
  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  List<dynamic> purposes = [];
  List<dynamic> helpers = [];
  bool busy = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final conn = await needAuth();
      final r = await callApi(conn.url, 'GET', '/consent', null, conn.token);
      final p = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        purposes = r['purposes'] as List;
        helpers = jsonDecode(p.getString('helper_log') ?? '[]') as List;
        busy = false;
      });
    } catch (e) {
      if (mounted) {
        toast(context, message(e));
        setState(() => busy = false);
      }
    }
  }

  Future<void> change(String purpose, bool on) async {
    try {
      final conn = await needAuth();
      await callApi(conn.url, 'POST',
          '/consent/$purpose/${on ? 'grant' : 'withdraw'}', null, conn.token);
      if (mounted) toast(context, tr('p_changed'));
      await reload();
    } catch (e) {
      if (mounted) toast(context, message(e));
    }
  }

  Future<void> export() async {
    try {
      final conn = await needAuth();
      final r = await callApi(conn.url, 'GET', '/me/export', null, conn.token);
      await Clipboard.setData(
          ClipboardData(text: const JsonEncoder.withIndent('  ').convert(r)));
      if (mounted) toast(context, tr('p_exported'));
    } catch (e) {
      if (mounted) toast(context, message(e));
    }
  }

  Future<void> deleteAccount() async {
    final v = await askFields(context, tr('p_delete_q'), [tr('password_label')],
        hidden: [true], type: TextInputType.text);
    if (v == null || !mounted) return;
    try {
      final conn = await needAuth();
      await callApi(
          conn.url, 'POST', '/me/delete', {'password': v[0]}, conn.token);
      if (!mounted) return;
      toast(context, tr('p_deleted'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      Text(tr('p_consents'), style: Theme.of(context).textTheme.titleMedium),
      for (final p in purposes)
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: p['granted'] == true,
            onChanged: p['required'] == true
                ? null
                : (v) => change(p['purpose'] as String, v),
            title: Text(tr(_consentText[p['purpose']] ?? '${p['purpose']}'),
                style: const TextStyle(fontSize: 13)),
            subtitle: p['required'] == true ? Text(tr('p_required')) : null),
      const Divider(height: 32),
      Text(tr('p_helper_log'), style: Theme.of(context).textTheme.titleMedium),
      if (helpers.isEmpty) Text(tr('p_none')),
      for (final h in helpers.reversed)
        ListTile(
            dense: true,
            title: Text('${h['helper']}'),
            subtitle: Text('${h['ts']}  |  Rs ${h['amount']}  |  ${h['shop']}')),
      const Divider(height: 32),
      FilledButton.tonal(onPressed: export, child: Text(tr('p_export'))),
      OutlinedButton(
          onPressed: deleteAccount,
          style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
          child: Text(tr('p_delete'))),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('btn_privacy'))),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(20), children: children),
    );
  }
}

// ---- my payment reviews -----------------------------------------------------
// The user's status view: which of their payments a person is checking, why,
// and what was decided.

class ReviewsPage extends StatefulWidget {
  const ReviewsPage({super.key});
  @override
  State<ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends State<ReviewsPage> {
  List<dynamic> cases = [];
  bool busy = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final conn = await needAuth();
      final r = await callApi(conn.url, 'GET', '/cases', null, conn.token);
      if (!mounted) return;
      setState(() {
        cases = r['cases'] as List;
        busy = false;
      });
    } catch (e) {
      if (mounted) {
        toast(context, message(e));
        setState(() => busy = false);
      }
    }
  }

  String reason(String code) {
    final t = tr('r_$code');
    return t == 'r_$code' ? code : t;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('rv_title')), actions: [
        IconButton(onPressed: load, icon: const Icon(Icons.refresh))
      ]),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : cases.isEmpty
              ? Center(child: Text(tr('p_none')))
              : ListView(padding: const EdgeInsets.all(12), children: [
                  for (final c in cases)
                    Card(
                        child: ListTile(
                      title: Text(
                          '${c['role'] == 'payer' ? tr('rv_payer') : tr('rv_shop')}: Rs ${c['amount']}'),
                      subtitle: Text([
                        tr('s_${c['status']}'),
                        if ((c['reason_codes'] as List).isNotEmpty)
                          '${tr('rv_why')}: ${(c['reason_codes'] as List).map((x) => reason('$x')).join(', ')}',
                        if ('${c['note'] ?? ''}'.isNotEmpty) '${c['note']}',
                      ].join('\n')),
                      isThreeLine: true,
                    )),
                ]),
    );
  }
}
