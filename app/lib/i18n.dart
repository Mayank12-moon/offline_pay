// Three languages: English, Hindi, Odia. Text with {name} gets values from tr(key, {...}).
// NOTE: Hindi and Odia text was written by an AI and must be reviewed by native speakers.
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'i18n_more.dart';

class Language {
  const Language(this.code, this.name, this.speech);
  final String code;
  final String name; // written in its own script
  final String speech; // text-to-speech locale
}

const List<Language> languages = [
  Language('en', 'English', 'en-IN'),
  Language('hi', 'हिन्दी', 'hi-IN'),
  Language('or', 'ଓଡ଼ିଆ', 'or-IN'),
  Language('bn', 'বাংলা', 'bn-IN'),
  Language('ta', 'தமிழ்', 'ta-IN'),
  Language('te', 'తెలుగు', 'te-IN'),
  Language('mr', 'मराठी', 'mr-IN'),
];

final ValueNotifier<String> lang = ValueNotifier<String>('en');
final ValueNotifier<bool> voiceOn = ValueNotifier<bool>(true);

Future<void> loadSettings() async {
  final p = await SharedPreferences.getInstance();
  final l = p.getString('lang');
  if (l != null && languages.any((x) => x.code == l)) lang.value = l;
  voiceOn.value = p.getBool('voice') ?? true;
}

Future<void> setLang(String code) async {
  lang.value = code;
  (await SharedPreferences.getInstance()).setString('lang', code);
}

Future<void> setVoice(bool on) async {
  voiceOn.value = on;
  (await SharedPreferences.getInstance()).setBool('voice', on);
}

String tr(String key, [Map<String, String> args = const {}]) {
  final row = _t[key];
  var s = row == null
      ? key
      : (row[lang.value] ?? moreLang[lang.value]?[key] ?? row['en'] ?? key);
  args.forEach((k, v) => s = s.replaceAll('{$k}', v));
  return s;
}

const Map<String, Map<String, String>> _t = {
  'app_title': {'en': 'Offline Pay', 'hi': 'Offline Pay', 'or': 'Offline Pay'},
  'tab_pay': {'en': 'Pay', 'hi': 'भुगतान', 'or': 'ଦେୟ'},
  'tab_shop': {'en': 'Shop', 'hi': 'दुकान', 'or': 'ଦୋକାନ'},
  'tab_account': {'en': 'Account', 'hi': 'खाता', 'or': 'ଖାତା'},
  'read_aloud': {'en': 'Read aloud', 'hi': 'बोलकर सुनाएँ', 'or': 'ଜୋରରେ ପଢ଼ନ୍ତୁ'},
  'sim_note': {
    'en': 'SIMULATION: the bank, UPI PIN and money here are fake.',
    'hi': 'सिमुलेशन: यहाँ बैंक, UPI पिन और पैसे नकली हैं।',
    'or': 'ସିମୁଲେସନ୍: ଏଠାରେ ବ୍ୟାଙ୍କ, UPI ପିନ୍ ଓ ଟଙ୍କା ନକଲି।'
  },
  'scan_title': {
    'en': 'Scan QR (hold steady)',
    'hi': 'QR स्कैन करें (फ़ोन स्थिर रखें)',
    'or': 'QR ସ୍କାନ୍ କରନ୍ତୁ (ଫୋନ୍ ସ୍ଥିର ରଖନ୍ତୁ)'
  },
  'qr_too_big': {
    'en': 'Data is too large for one QR code',
    'hi': 'एक QR कोड के लिए डेटा बहुत बड़ा है',
    'or': 'ଗୋଟିଏ QR କୋଡ୍ ପାଇଁ ଡାଟା ବହୁତ ବଡ଼'
  },
  'cancel': {'en': 'Cancel', 'hi': 'रद्द करें', 'or': 'ବାତିଲ୍'},
  'ok': {'en': 'OK', 'hi': 'ठीक है', 'or': 'ଠିକ୍ ଅଛି'},
  'yes': {'en': 'Yes', 'hi': 'हाँ', 'or': 'ହଁ'},
  'no': {'en': 'No', 'hi': 'नहीं', 'or': 'ନା'},
  'cont': {'en': 'Continue', 'hi': 'आगे बढ़ें', 'or': 'ଆଗକୁ ଯାଆନ୍ତୁ'},
  'need_server': {
    'en': 'Connect to the server first (Account tab)',
    'hi': 'पहले सर्वर से जुड़ें (खाता टैब)',
    'or': 'ପ୍ରଥମେ ସର୍ଭର୍ ସହ ଯୋଗ ଦିଅନ୍ତୁ (ଖାତା ଟ୍ୟାବ୍)'
  },
  'need_login': {
    'en': 'Log in first (Account tab)',
    'hi': 'पहले लॉग इन करें (खाता टैब)',
    'or': 'ପ୍ରଥମେ ଲଗ୍ ଇନ୍ କରନ୍ତୁ (ଖାତା ଟ୍ୟାବ୍)'
  },
  'create_intro': {
    'en': 'Create a wallet from your simulated bank account (log in on the Account tab first)',
    'hi': 'अपने सिमुलेटेड बैंक खाते से वॉलेट बनाएँ (पहले खाता टैब में लॉग इन करें)',
    'or': 'ଆପଣଙ୍କ ସିମୁଲେଟେଡ୍ ବ୍ୟାଙ୍କ ଖାତାରୁ ୱାଲେଟ୍ ତିଆରି କରନ୍ତୁ (ପ୍ରଥମେ ଖାତା ଟ୍ୟାବ୍‌ରେ ଲଗ୍ ଇନ୍ କରନ୍ତୁ)'
  },
  'amount_label': {
    'en': 'Money to move to wallet (1 to {max})',
    'hi': 'वॉलेट में डालने के लिए पैसे (1 से {max})',
    'or': 'ୱାଲେଟ୍‌ରେ ରଖିବାକୁ ଟଙ୍କା (1 ରୁ {max})'
  },
  'amount_range': {
    'en': 'Amount must be 1 to {max}',
    'hi': 'राशि 1 से {max} के बीच होनी चाहिए',
    'or': 'ରାଶି 1 ରୁ {max} ମଧ୍ୟରେ ହେବା ଉଚିତ'
  },
  'upi_label': {'en': 'Your UPI PIN (simulated)', 'hi': 'आपका UPI पिन (नकली)', 'or': 'ଆପଣଙ୍କ UPI ପିନ୍ (ନକଲି)'},
  'upi_hint': {
    'en': 'Enter your UPI PIN (4 to 6 digits)',
    'hi': 'अपना UPI पिन डालें (4 से 6 अंक)',
    'or': 'ଆପଣଙ୍କ UPI ପିନ୍ ଦିଅନ୍ତୁ (4 ରୁ 6 ଅଙ୍କ)'
  },
  'wpin_label': {
    'en': 'Choose a wallet PIN (4+ digits)',
    'hi': 'वॉलेट पिन चुनें (4+ अंक)',
    'or': 'ୱାଲେଟ୍ ପିନ୍ ବାଛନ୍ତୁ (4+ ଅଙ୍କ)'
  },
  'wpin_hint': {
    'en': 'Wallet PIN must be 4 or more digits',
    'hi': 'वॉलेट पिन कम से कम 4 अंकों का होना चाहिए',
    'or': 'ୱାଲେଟ୍ ପିନ୍ ଅତିକମରେ 4 ଅଙ୍କର ହେବା ଉଚିତ'
  },
  'btn_create': {'en': 'Create wallet', 'hi': 'वॉलेट बनाएँ', 'or': 'ୱାଲେଟ୍ ତିଆରି କରନ୍ତୁ'},
  'balance': {'en': 'Wallet balance: Rs {n}', 'hi': 'वॉलेट में बचे: ₹{n}', 'or': 'ୱାଲେଟ୍‌ରେ ଅଛି: ₹{n}'},
  'expires': {'en': 'expires {d}', 'hi': 'समाप्ति {d}', 'or': 'ମିଆଦ {d}'},
  'expired': {'en': '(EXPIRED)', 'hi': '(समाप्त)', 'or': '(ମିଆଦ ଶେଷ)'},
  'locked': {
    'en': 'Wallet locked after wrong PINs',
    'hi': 'गलत पिन के बाद वॉलेट लॉक है',
    'or': 'ଭୁଲ୍ ପିନ୍ ପରେ ୱାଲେଟ୍ ଲକ୍ ହୋଇଛି'
  },
  'btn_scan_pay': {
    'en': 'Scan bill and pay (works offline)',
    'hi': 'बिल स्कैन करके भुगतान करें (बिना इंटरनेट)',
    'or': 'ବିଲ୍ ସ୍କାନ୍ କରି ଦେୟ ଦିଅନ୍ତୁ (ଇଣ୍ଟରନେଟ୍ ବିନା)'
  },
  'btn_assist': {
    'en': 'Help me pay (assisted mode)',
    'hi': 'भुगतान में मदद चाहिए (सहायता मोड)',
    'or': 'ଦେୟରେ ସାହାଯ୍ୟ ଦରକାର (ସହାୟତା ମୋଡ୍)'
  },
  'btn_add': {
    'en': 'Add money from bank (online)',
    'hi': 'बैंक से पैसे जोड़ें (इंटरनेट चाहिए)',
    'or': 'ବ୍ୟାଙ୍କରୁ ଟଙ୍କା ଯୋଗ କରନ୍ତୁ (ଇଣ୍ଟରନେଟ୍ ଦରକାର)'
  },
  'add_title': {
    'en': 'Add money from bank (simulated)',
    'hi': 'बैंक से पैसे जोड़ें (नकली)',
    'or': 'ବ୍ୟାଙ୍କରୁ ଟଙ୍କା ଯୋଗ କରନ୍ତୁ (ନକଲି)'
  },
  'amount_rs': {'en': 'Amount (Rs)', 'hi': 'राशि (₹)', 'or': 'ରାଶି (₹)'},
  'upi_short': {'en': 'UPI PIN', 'hi': 'UPI पिन', 'or': 'UPI ପିନ୍'},
  'added': {'en': 'Added Rs {n} to your wallet', 'hi': 'वॉलेट में ₹{n} जुड़ गए', 'or': 'ୱାଲେଟ୍‌ରେ ₹{n} ଯୋଗ ହେଲା'},
  'btn_renew': {
    'en': 'Renew wallet (online)',
    'hi': 'वॉलेट नवीनीकृत करें (इंटरनेट चाहिए)',
    'or': 'ୱାଲେଟ୍ ନବୀକରଣ କରନ୍ତୁ (ଇଣ୍ଟରନେଟ୍ ଦରକାର)'
  },
  'renewed': {'en': 'Renewed for 7 days', 'hi': '7 दिन के लिए नवीनीकृत', 'or': '7 ଦିନ ପାଇଁ ନବୀକରଣ ହେଲା'},
  'show_shop': {
    'en': 'Show this to the shop, so it can scan your payment:',
    'hi': 'यह दुकानदार को दिखाएँ ताकि वह आपका भुगतान स्कैन कर सके:',
    'or': 'ଏହା ଦୋକାନୀଙ୍କୁ ଦେଖାନ୍ତୁ, ଯେପରି ସେ ଆପଣଙ୍କ ଦେୟ ସ୍କାନ୍ କରିପାରିବେ:'
  },
  'btn_delete_wallet': {
    'en': 'Delete wallet (demo reset)',
    'hi': 'वॉलेट हटाएँ (डेमो रीसेट)',
    'or': 'ୱାଲେଟ୍ ହଟାନ୍ତୁ (ଡେମୋ ରିସେଟ୍)'
  },
  'del_title': {
    'en': 'Delete this wallet from the phone?',
    'hi': 'इस फ़ोन से वॉलेट हटाएँ?',
    'or': 'ଏହି ଫୋନ୍‌ରୁ ୱାଲେଟ୍ ହଟାଇବେ?'
  },
  'del_body': {
    'en': 'Demo only. The money in it is lost.',
    'hi': 'केवल डेमो। इसमें का पैसा चला जाएगा।',
    'or': 'କେବଳ ଡେମୋ। ଏଥିରେ ଥିବା ଟଙ୍କା ଚାଲିଯିବ।'
  },
  'delete': {'en': 'Delete', 'hi': 'हटाएँ', 'or': 'ହଟାନ୍ତୁ'},
  'bad_bill': {'en': 'Not a valid bill QR', 'hi': 'यह सही बिल QR नहीं है', 'or': 'ଏହା ସଠିକ୍ ବିଲ୍ QR ନୁହେଁ'},
  'pay_q': {'en': 'Pay Rs {n} to {shop}?', 'hi': '{shop} को ₹{n} दें?', 'or': '{shop}କୁ ₹{n} ଦେବେ?'},
  'enter_pin': {'en': 'Enter wallet PIN', 'hi': 'वॉलेट पिन डालें', 'or': 'ୱାଲେଟ୍ ପିନ୍ ଦିଅନ୍ତୁ'},
  'pin': {'en': 'PIN', 'hi': 'पिन', 'or': 'ପିନ୍'},
  'shop_name': {'en': 'Shop name', 'hi': 'दुकान का नाम', 'or': 'ଦୋକାନର ନାମ'},
  'enter_shop': {'en': 'Enter the shop name', 'hi': 'दुकान का नाम डालें', 'or': 'ଦୋକାନର ନାମ ଦିଅନ୍ତୁ'},
  'bill_amount': {'en': 'Bill amount (Rs)', 'hi': 'बिल की राशि (₹)', 'or': 'ବିଲ୍ ରାଶି (₹)'},
  'enter_range': {'en': 'Enter 1 to {max}', 'hi': '1 से {max} के बीच डालें', 'or': '1 ରୁ {max} ମଧ୍ୟରେ ଦିଅନ୍ତୁ'},
  'btn_show_bill': {'en': 'Show bill QR', 'hi': 'बिल QR दिखाएँ', 'or': 'ବିଲ୍ QR ଦେଖାନ୍ତୁ'},
  'btn_scan_customer': {
    'en': 'Scan customer payment (offline)',
    'hi': 'ग्राहक का भुगतान स्कैन करें (बिना इंटरनेट)',
    'or': 'ଗ୍ରାହକଙ୍କ ଦେୟ ସ୍କାନ୍ କରନ୍ତୁ (ଇଣ୍ଟରନେଟ୍ ବିନା)'
  },
  'verified': {
    'en': 'Payment received: Rs {n}',
    'hi': 'भुगतान बिना इंटरनेट जाँचा गया: ₹{n}',
    'or': 'ଦେୟ ଇଣ୍ଟରନେଟ୍ ବିନା ଯାଞ୍ଚ ହେଲା: ₹{n}'
  },
  'waiting': {'en': 'Waiting to sync: {n}', 'hi': 'सिंक होना बाकी: {n}', 'or': 'ସିଙ୍କ୍ ବାକି: {n}'},
  'blocked_known': {'en': 'blocked wallets known: {n}', 'hi': 'ज्ञात ब्लॉक वॉलेट: {n}', 'or': 'ଜଣା ବ୍ଲକ୍ ୱାଲେଟ୍: {n}'},
  'btn_sync': {
    'en': 'Sync with server (online)',
    'hi': 'सर्वर से सिंक करें (इंटरनेट चाहिए)',
    'or': 'ସର୍ଭର୍ ସହ ସିଙ୍କ୍ କରନ୍ତୁ (ଇଣ୍ଟରନେଟ୍ ଦରକାର)'
  },
  'btn_payout': {
    'en': 'Withdraw settled earnings to bank (online)',
    'hi': 'कमाई बैंक में निकालें (इंटरनेट चाहिए)',
    'or': 'ଆୟ ବ୍ୟାଙ୍କକୁ ଉଠାନ୍ତୁ (ଇଣ୍ଟରନେଟ୍ ଦରକାର)'
  },
  'sales': {'en': 'Sales', 'hi': 'बिक्री', 'or': 'ବିକ୍ରି'},
  'nothing_sync': {'en': 'Nothing to sync', 'hi': 'सिंक करने के लिए कुछ नहीं', 'or': 'ସିଙ୍କ୍ କରିବାକୁ କିଛି ନାହିଁ'},
  'paid_out': {
    'en': 'Withdrew Rs {n} to your simulated bank. Bank balance: Rs {b}',
    'hi': '₹{n} आपके सिमुलेटेड बैंक में निकाले। बैंक में: ₹{b}',
    'or': '₹{n} ଆପଣଙ୍କ ସିମୁଲେଟେଡ୍ ବ୍ୟାଙ୍କକୁ ଉଠାଗଲା। ବ୍ୟାଙ୍କରେ: ₹{b}'
  },
  'sync_settled': {'en': 'Settled: {rest}', 'hi': 'निपटाया गया: {rest}', 'or': 'ନିଷ୍ପତ୍ତି ହେଲା: {rest}'},
  'sync_held': {
    'en': 'Held for a person to review. See the result in Account, My payment reviews.',
    'hi': 'एक व्यक्ति की जाँच के लिए रोका गया। नतीजा खाता में "मेरे भुगतान की समीक्षा" में देखें।',
    'or': 'ଜଣେ ବ୍ୟକ୍ତିଙ୍କ ସମୀକ୍ଷା ପାଇଁ ରଖାଯାଇଛି। ଫଳ ଖାତାରେ "ମୋ ଦେୟ ସମୀକ୍ଷା"ରେ ଦେଖନ୍ତୁ।'
  },
  'sync_other': {'en': '{rest}', 'hi': '{rest}', 'or': '{rest}'},
  'risk_title': {'en': 'Unusual payment', 'hi': 'असामान्य भुगतान', 'or': 'ଅସାଧାରଣ ଦେୟ'},
  'risk_body': {
    'en': 'This payment looks unusual: {why}. Accept anyway?',
    'hi': 'यह भुगतान असामान्य लगता है: {why}। फिर भी स्वीकार करें?',
    'or': 'ଏହି ଦେୟ ଅସାଧାରଣ ଲାଗୁଛି: {why}। ତଥାପି ଗ୍ରହଣ କରିବେ?'
  },
  'r_amount_ratio': {
    'en': 'a large part of the wallet',
    'hi': 'वॉलेट का बड़ा हिस्सा',
    'or': 'ୱାଲେଟ୍‌ର ବଡ଼ ଅଂଶ'
  },
  'r_day_ratio': {
    'en': 'most of today\'s limit is used',
    'hi': 'आज की सीमा का ज़्यादातर हिस्सा इस्तेमाल हो गया',
    'or': 'ଆଜିର ସୀମାର ଅଧିକାଂଶ ବ୍ୟବହୃତ'
  },
  'r_total_ratio': {
    'en': 'the wallet is almost empty after this',
    'hi': 'इसके बाद वॉलेट लगभग खाली हो जाएगा',
    'or': 'ଏହା ପରେ ୱାଲେଟ୍ ପ୍ରାୟ ଖାଲି ହେବ'
  },
  'r_round_amount': {'en': 'a round, large amount', 'hi': 'गोल बड़ी राशि', 'or': 'ଗୋଲ୍ ବଡ଼ ରାଶି'},
  'r_near_cap': {
    'en': 'close to the per-payment limit',
    'hi': 'प्रति भुगतान सीमा के करीब',
    'or': 'ପ୍ରତି ଦେୟ ସୀମା ନିକଟରେ'
  },
  'r_new_wallet': {'en': 'a very new wallet', 'hi': 'बहुत नया वॉलेट', 'or': 'ବହୁତ ନୂଆ ୱାଲେଟ୍'},
  'r_burst': {
    'en': 'many payments together',
    'hi': 'एक साथ कई भुगतान',
    'or': 'ଏକାସାଙ୍ଗରେ ଅନେକ ଦେୟ'
  },
  'r_many_shops': {
    'en': 'used at several shops in one day',
    'hi': 'एक दिन में कई दुकानों पर इस्तेमाल',
    'or': 'ଗୋଟିଏ ଦିନରେ ଅନେକ ଦୋକାନରେ ବ୍ୟବହୃତ'
  },
  'r_no_ai_consent': {
    'en': 'checked by a person because automatic checks are switched off',
    'hi': 'स्वचालित जाँच बंद होने से एक व्यक्ति जाँच रहा है',
    'or': 'ସ୍ୱୟଂଚାଳିତ ଯାଞ୍ଚ ବନ୍ଦ ଥିବାରୁ ଜଣେ ବ୍ୟକ୍ତି ଯାଞ୍ଚ କରୁଛନ୍ତି'
  },
  'server_addr': {
    'en': 'Server address (shown when you run server.py)',
    'hi': 'सर्वर का पता (server.py चलाने पर दिखता है)',
    'or': 'ସର୍ଭର୍ ଠିକଣା (server.py ଚଲାଇଲେ ଦେଖାଯାଏ)'
  },
  'btn_connect': {'en': 'Connect', 'hi': 'जुड़ें', 'or': 'ଯୋଗ ଦିଅନ୍ତୁ'},
  'st_not_connected': {'en': 'Not connected', 'hi': 'जुड़ा नहीं है', 'or': 'ଯୋଗ ହୋଇନାହିଁ'},
  'st_earlier': {'en': 'Connected earlier', 'hi': 'पहले जुड़ा था', 'or': 'ପୂର୍ବରୁ ଯୋଗ ହୋଇଥିଲା'},
  'st_connected': {'en': 'Connected. Server key {k}...', 'hi': 'जुड़ गया। सर्वर कुंजी {k}...', 'or': 'ଯୋଗ ହେଲା। ସର୍ଭର୍ କି {k}...'},
  'open_account': {
    'en': 'Open a simulated bank account (starts with Rs 10,000 of fake money), or log in',
    'hi': 'सिमुलेटेड बैंक खाता खोलें (₹10,000 नकली पैसों से शुरू), या लॉग इन करें',
    'or': 'ସିମୁଲେଟେଡ୍ ବ୍ୟାଙ୍କ ଖାତା ଖୋଲନ୍ତୁ (₹10,000 ନକଲି ଟଙ୍କାରୁ ଆରମ୍ଭ), ବା ଲଗ୍ ଇନ୍ କରନ୍ତୁ'
  },
  'name_label': {'en': 'Name (sign up only)', 'hi': 'नाम (केवल साइन अप के लिए)', 'or': 'ନାମ (କେବଳ ସାଇନ୍ ଅପ୍ ପାଇଁ)'},
  'phone_label': {'en': 'Phone (10 digits)', 'hi': 'फ़ोन (10 अंक)', 'or': 'ଫୋନ୍ (10 ଅଙ୍କ)'},
  'password_label': {'en': 'Password (8+ characters)', 'hi': 'पासवर्ड (8+ अक्षर)', 'or': 'ପାସୱାର୍ଡ (8+ ଅକ୍ଷର)'},
  'upi_signup': {
    'en': 'UPI PIN, 4 to 6 digits (sign up only)',
    'hi': 'UPI पिन, 4 से 6 अंक (केवल साइन अप के लिए)',
    'or': 'UPI ପିନ୍, 4 ରୁ 6 ଅଙ୍କ (କେବଳ ସାଇନ୍ ଅପ୍ ପାଇଁ)'
  },
  'c_payments': {
    'en': 'Required: we keep your name, phone, wallet and payment records to run your wallet. Only you and the review team can see them.',
    'hi': 'ज़रूरी: वॉलेट चलाने के लिए हम आपका नाम, फ़ोन, वॉलेट और भुगतान रिकॉर्ड रखते हैं। इन्हें केवल आप और समीक्षा टीम देख सकती है।',
    'or': 'ଆବଶ୍ୟକ: ୱାଲେଟ୍ ଚଲାଇବାକୁ ଆମେ ଆପଣଙ୍କ ନାମ, ଫୋନ୍, ୱାଲେଟ୍ ଓ ଦେୟ ରେକର୍ଡ ରଖୁ। କେବଳ ଆପଣ ଓ ସମୀକ୍ଷା ଦଳ ଦେଖିପାରିବେ।'
  },
  'c_fraud': {
    'en': 'Optional: let an automatic check look at your payment pattern to catch fraud. A person decides on anything risky. If you say no, larger payments are checked by a person.',
    'hi': 'वैकल्पिक: धोखाधड़ी पकड़ने के लिए स्वचालित जाँच को आपके भुगतान का तरीका देखने दें। जोखिम वाली बात पर व्यक्ति फ़ैसला करता है। मना करने पर बड़े भुगतान व्यक्ति जाँचेगा।',
    'or': 'ଇଚ୍ଛାଧୀନ: ଠକେଇ ଧରିବାକୁ ସ୍ୱୟଂଚାଳିତ ଯାଞ୍ଚକୁ ଆପଣଙ୍କ ଦେୟ ଢାଞ୍ଚା ଦେଖିବାକୁ ଦିଅନ୍ତୁ। ବିପଦପୂର୍ଣ୍ଣ ବିଷୟରେ ଜଣେ ବ୍ୟକ୍ତି ନିଷ୍ପତ୍ତି ନିଅନ୍ତି। ନା କହିଲେ ବଡ଼ ଦେୟ ଜଣେ ବ୍ୟକ୍ତି ଯାଞ୍ଚ କରିବେ।'
  },
  'need_consent': {
    'en': 'Please tick the required consent to open an account',
    'hi': 'खाता खोलने के लिए ज़रूरी सहमति पर निशान लगाएँ',
    'or': 'ଖାତା ଖୋଲିବାକୁ ଆବଶ୍ୟକ ସମ୍ମତିରେ ଚିହ୍ନ ଦିଅନ୍ତୁ'
  },
  'btn_signup': {'en': 'Sign up', 'hi': 'साइन अप', 'or': 'ସାଇନ୍ ଅପ୍'},
  'btn_login': {'en': 'Log in', 'hi': 'लॉग इन', 'or': 'ଲଗ୍ ଇନ୍'},
  'signed_in': {'en': 'Signed in as {name}', 'hi': '{name} के रूप में लॉग इन', 'or': '{name} ଭାବେ ଲଗ୍ ଇନ୍'},
  'bank_balance': {
    'en': 'Simulated bank balance: Rs {n}',
    'hi': 'सिमुलेटेड बैंक बैलेंस: ₹{n}',
    'or': 'ସିମୁଲେଟେଡ୍ ବ୍ୟାଙ୍କ ବାଲାନ୍ସ: ₹{n}'
  },
  'btn_refresh': {'en': 'Refresh', 'hi': 'ताज़ा करें', 'or': 'ରିଫ୍ରେସ୍'},
  'btn_logout': {'en': 'Log out', 'hi': 'लॉग आउट', 'or': 'ଲଗ୍ ଆଉଟ୍'},
  'recent': {'en': 'Recent bank activity', 'hi': 'हाल की बैंक गतिविधि', 'or': 'ସମ୍ପ୍ରତି ବ୍ୟାଙ୍କ କାରବାର'},
  'btn_privacy': {'en': 'My privacy and data', 'hi': 'मेरी गोपनीयता और डेटा', 'or': 'ମୋ ଗୋପନୀୟତା ଓ ଡାଟା'},
  'btn_reviews': {'en': 'My payment reviews', 'hi': 'मेरे भुगतान की समीक्षा', 'or': 'ମୋ ଦେୟ ସମୀକ୍ଷା'},
  'p_consents': {'en': 'What you agreed to', 'hi': 'आपने किस पर सहमति दी', 'or': 'ଆପଣ କ’ଣରେ ସମ୍ମତି ଦେଇଛନ୍ତି'},
  'p_required': {'en': 'Required to use the service', 'hi': 'सेवा के लिए ज़रूरी', 'or': 'ସେବା ପାଇଁ ଆବଶ୍ୟକ'},
  'p_changed': {'en': 'Saved', 'hi': 'सहेजा गया', 'or': 'ସେଭ୍ ହେଲା'},
  'p_export': {'en': 'Download a copy of my data', 'hi': 'मेरे डेटा की कॉपी लें', 'or': 'ମୋ ଡାଟାର କପି ନିଅନ୍ତୁ'},
  'p_exported': {
    'en': 'Copied to the clipboard. Paste it into a note to keep it.',
    'hi': 'क्लिपबोर्ड पर कॉपी हो गया। रखने के लिए इसे नोट में चिपका लें।',
    'or': 'କ୍ଲିପବୋର୍ଡରେ କପି ହେଲା। ରଖିବାକୁ ନୋଟ୍‌ରେ ପେଷ୍ଟ କରନ୍ତୁ।'
  },
  'p_delete': {'en': 'Delete my account and data', 'hi': 'मेरा खाता और डेटा हटाएँ', 'or': 'ମୋ ଖାତା ଓ ଡାଟା ହଟାନ୍ତୁ'},
  'p_delete_q': {
    'en': 'Delete your account? Enter your password.',
    'hi': 'खाता हटाएँ? अपना पासवर्ड डालें।',
    'or': 'ଖାତା ହଟାଇବେ? ଆପଣଙ୍କ ପାସୱାର୍ଡ ଦିଅନ୍ତୁ।'
  },
  'p_deleted': {'en': 'Account deleted', 'hi': 'खाता हटा दिया गया', 'or': 'ଖାତା ହଟାଗଲା'},
  'p_helper_log': {'en': 'People who helped me pay', 'hi': 'जिन्होंने भुगतान में मेरी मदद की', 'or': 'ଯେଉଁମାନେ ଦେୟରେ ମୋତେ ସାହାଯ୍ୟ କଲେ'},
  'p_none': {'en': 'Nothing yet', 'hi': 'अभी कुछ नहीं', 'or': 'ଏପର୍ଯ୍ୟନ୍ତ କିଛି ନାହିଁ'},
  'rv_title': {'en': 'My payment reviews', 'hi': 'मेरे भुगतान की समीक्षा', 'or': 'ମୋ ଦେୟ ସମୀକ୍ଷା'},
  'rv_why': {'en': 'Why', 'hi': 'कारण', 'or': 'କାରଣ'},
  'rv_payer': {'en': 'You paid', 'hi': 'आपने भुगतान किया', 'or': 'ଆପଣ ଦେଲେ'},
  'rv_shop': {'en': 'Paid to your shop', 'hi': 'आपकी दुकान को भुगतान', 'or': 'ଆପଣଙ୍କ ଦୋକାନକୁ ଦେୟ'},
  's_open': {'en': 'Waiting for a person to decide', 'hi': 'व्यक्ति के फ़ैसले का इंतज़ार', 'or': 'ଜଣେ ବ୍ୟକ୍ତିଙ୍କ ନିଷ୍ପତ୍ତି ଅପେକ୍ଷା'},
  's_approved': {'en': 'Approved and paid', 'hi': 'मंज़ूर और भुगतान हो गया', 'or': 'ଅନୁମୋଦିତ ଓ ଦେୟ ହେଲା'},
  's_rejected': {'en': 'Rejected by a person', 'hi': 'व्यक्ति ने अस्वीकार किया', 'or': 'ଜଣେ ବ୍ୟକ୍ତି ଅସ୍ୱୀକାର କଲେ'},
  's_failed_rules': {'en': 'Could not be settled', 'hi': 'निपटाया नहीं जा सका', 'or': 'ନିଷ୍ପତ୍ତି ହୋଇପାରିଲା ନାହିଁ'},
  'a_title': {'en': 'Assisted pay', 'hi': 'सहायता से भुगतान', 'or': 'ସହାୟତା ସହ ଦେୟ'},
  'a_who': {
    'en': 'Who is helping you? (optional)',
    'hi': 'आपकी मदद कौन कर रहा है? (वैकल्पिक)',
    'or': 'ଆପଣଙ୍କୁ କିଏ ସାହାଯ୍ୟ କରୁଛି? (ଇଚ୍ଛାଧୀନ)'
  },
  'a_agree': {
    'en': 'I agree that {name} helps me with this payment',
    'hi': 'मैं सहमत हूँ कि {name} इस भुगतान में मेरी मदद करे',
    'or': 'ମୁଁ ସମ୍ମତ ଯେ {name} ଏହି ଦେୟରେ ମୋତେ ସାହାଯ୍ୟ କରନ୍ତୁ'
  },
  'a_need_agree': {
    'en': 'Please tick that you agree to the helper',
    'hi': 'कृपया सहायक के लिए सहमति पर निशान लगाएँ',
    'or': 'ଦୟାକରି ସହାୟକଙ୍କ ପାଇଁ ସମ୍ମତିରେ ଚିହ୍ନ ଦିଅନ୍ତୁ'
  },
  'a_scan': {'en': 'Scan the shop\'s QR', 'hi': 'दुकान का QR स्कैन करें', 'or': 'ଦୋକାନର QR ସ୍କାନ୍ କରନ୍ତୁ'},
  'a_paste': {'en': 'Paste bill text instead', 'hi': 'इसके बजाय बिल का टेक्स्ट चिपकाएँ', 'or': 'ବଦଳରେ ବିଲ୍ ଟେକ୍ସଟ୍ ପେଷ୍ଟ କରନ୍ତୁ'},
  'a_repeat': {'en': 'Hear again', 'hi': 'फिर से सुनें', 'or': 'ପୁଣି ଶୁଣନ୍ତୁ'},
  'a_pin': {
    'en': 'Enter your PIN yourself. Helper, please look away.',
    'hi': 'अपना पिन खुद डालें। सहायक कृपया दूसरी ओर देखें।',
    'or': 'ଆପଣଙ୍କ ପିନ୍ ନିଜେ ଦିଅନ୍ତୁ। ସହାୟକ, ଦୟାକରି ଅନ୍ୟ ଆଡ଼େ ଦେଖନ୍ତୁ।'
  },
  'a_done': {
    'en': 'Done. Show this screen to the shop.',
    'hi': 'हो गया। यह स्क्रीन दुकानदार को दिखाएँ।',
    'or': 'ହୋଇଗଲା। ଏହି ସ୍କ୍ରିନ୍ ଦୋକାନୀଙ୍କୁ ଦେଖାନ୍ତୁ।'
  },
  'a_no_wallet': {
    'en': 'Create a wallet first (Pay tab)',
    'hi': 'पहले वॉलेट बनाएँ (भुगतान टैब)',
    'or': 'ପ୍ରଥମେ ୱାଲେଟ୍ ତିଆରି କରନ୍ତୁ (ଦେୟ ଟ୍ୟାବ୍)'
  },
  'received_say': {
    'en': 'Payment of {n} rupees received',
    'hi': '{n} रुपये का भुगतान मिला',
    'or': '{n} ଟଙ୍କାର ଦେୟ ମିଳିଲା'
  },
  'choose_lang': {'en': 'Language', 'hi': 'भाषा', 'or': 'ଭାଷା'},
  'copied': {'en': 'Copied', 'hi': 'कॉपी हो गया', 'or': 'କପି ହେଲା'},
  'btn_bill_id': {'en': 'Pay with bill ID', 'hi': 'बिल आईडी से भुगतान करें', 'or': 'ବିଲ୍ ID ସହ ଦେୟ ଦିଅନ୍ତୁ'},
  'bid_shop': {'en': 'Shop name, exactly as shown', 'hi': 'दुकान का नाम, जैसा दिखता है वैसा', 'or': 'ଦୋକାନର ନାମ, ଯେପରି ଦେଖାଯାଏ'},
  'bid_id': {'en': 'Bill ID (8 letters or numbers)', 'hi': 'बिल आईडी (8 अक्षर या अंक)', 'or': 'ବିଲ୍ ID (8 ଅକ୍ଷର ବା ଅଙ୍କ)'},
  'bid_bad': {'en': 'Check the shop name, bill ID and amount', 'hi': 'दुकान का नाम, बिल आईडी और राशि जाँचें', 'or': 'ଦୋକାନ ନାମ, ବିଲ୍ ID ଓ ରାଶି ଯାଞ୍ଚ କରନ୍ତୁ'},
  'bill_id_label': {'en': 'Bill ID', 'hi': 'बिल आईडी', 'or': 'ବିଲ୍ ID'},
  'btn_copy_id': {'en': 'Copy bill ID', 'hi': 'बिल आईडी कॉपी करें', 'or': 'ବିଲ୍ ID କପି କରନ୍ତୁ'},
  'btn_copy_pay': {'en': 'Copy payment code', 'hi': 'भुगतान कोड कॉपी करें', 'or': 'ଦେୟ କୋଡ୍ କପି କରନ୍ତୁ'},
  'btn_paste_pay': {'en': 'Paste customer payment code', 'hi': 'ग्राहक का भुगतान कोड चिपकाएँ', 'or': 'ଗ୍ରାହକଙ୍କ ଦେୟ କୋଡ୍ ପେଷ୍ଟ କରନ୍ତୁ'},
  'paste_pay_label': {'en': 'Payment code', 'hi': 'भुगतान कोड', 'or': 'ଦେୟ କୋଡ୍'},
  'bid_help': {'en': 'No camera? The customer can type the shop name, this Bill ID and the amount.', 'hi': 'कैमरा नहीं है? ग्राहक दुकान का नाम, यह बिल आईडी और राशि टाइप कर सकता है।', 'or': 'କ୍ୟାମେରା ନାହିଁ? ଗ୍ରାହକ ଦୋକାନ ନାମ, ଏହି ବିଲ୍ ID ଓ ରାଶି ଟାଇପ୍ କରିପାରିବେ।'},
  'sec_server': {'en': 'Server', 'hi': 'सर्वर', 'or': 'ସର୍ଭର୍'},
  'today_label': {'en': 'Today', 'hi': 'आज', 'or': 'ଆଜି'},
  'today_line': {'en': '{n} payments · {w} waiting to sync', 'hi': '{n} भुगतान · {w} सिंक होना बाकी', 'or': '{n} ଦେୟ · {w} ସିଙ୍କ୍ ବାକି'},
  'paid_ok_title': {'en': 'Payment ready', 'hi': 'भुगतान तैयार', 'or': 'ଦେୟ ପ୍ରସ୍ତୁତ'},
  'paid_ok_line': {'en': 'Show the QR to the shop.', 'hi': 'QR दुकानदार को दिखाएँ।', 'or': 'QR ଦୋକାନୀଙ୍କୁ ଦେଖାନ୍ତୁ।'},
  'f_title': {'en': 'This payment did not go through', 'hi': 'यह भुगतान नहीं हो पाया', 'or': 'ଏହି ଦେୟ ହୋଇପାରିଲା ନାହିଁ'},
  'f_nomoney': {'en': 'Your wallet does not have enough money. Add money from the bank when you have internet.', 'hi': 'आपके वॉलेट में पैसे कम हैं। इंटरनेट होने पर बैंक से पैसे जोड़ें।', 'or': 'ଆପଣଙ୍କ ୱାଲେଟ୍‌ରେ ଟଙ୍କା ଯଥେଷ୍ଟ ନାହିଁ। ଇଣ୍ଟରନେଟ୍ ଥିଲେ ବ୍ୟାଙ୍କରୁ ଟଙ୍କା ଯୋଗ କରନ୍ତୁ।'},
  'f_pin': {'en': 'The PIN was wrong, or the wallet is locked. Try again carefully. If it is locked, renew the wallet online.', 'hi': 'पिन गलत था या वॉलेट लॉक है। ध्यान से फिर कोशिश करें। लॉक हो तो इंटरनेट पर वॉलेट नवीनीकृत करें।', 'or': 'ପିନ୍ ଭୁଲ୍ ଥିଲା ବା ୱାଲେଟ୍ ଲକ୍ ହୋଇଛି। ଧ୍ୟାନରେ ପୁଣି ଚେଷ୍ଟା କରନ୍ତୁ। ଲକ୍ ହୋଇଥିଲେ ଅନଲାଇନ୍‌ରେ ନବୀକରଣ କରନ୍ତୁ।'},
  'f_expired': {'en': 'This wallet has expired. Connect to the internet and renew it.', 'hi': 'इस वॉलेट की अवधि खत्म हो गई है। इंटरनेट से जुड़कर इसे नवीनीकृत करें।', 'or': 'ଏହି ୱାଲେଟ୍‌ର ମିଆଦ ଶେଷ ହୋଇଛି। ଇଣ୍ଟରନେଟ୍ ସହ ଯୋଗ ଦେଇ ନବୀକରଣ କରନ୍ତୁ।'},
  'f_limit': {'en': 'This is over the safe limit for offline payments. Pay a smaller amount.', 'hi': 'यह बिना इंटरनेट भुगतान की सुरक्षित सीमा से ज़्यादा है। कम राशि दें।', 'or': 'ଏହା ଇଣ୍ଟରନେଟ୍ ବିନା ଦେୟର ସୁରକ୍ଷିତ ସୀମାଠାରୁ ଅଧିକ। କମ୍ ରାଶି ଦିଅନ୍ତୁ।'},
  'f_bill': {'en': 'The bill is not valid, was already paid, or does not match. Ask the shop to show a new bill.', 'hi': 'बिल सही नहीं है, पहले ही चुकाया जा चुका है, या मेल नहीं खाता। दुकानदार से नया बिल दिखाने को कहें।', 'or': 'ବିଲ୍ ସଠିକ୍ ନୁହେଁ, ଆଗରୁ ଦିଆଯାଇଛି, ବା ମେଳ ଖାଉନାହିଁ। ଦୋକାନୀଙ୍କୁ ନୂଆ ବିଲ୍ ଦେଖାଇବାକୁ କୁହନ୍ତୁ।'},
  'f_blocked': {'en': 'This wallet is blocked for safety. Use Report a problem and a person will look.', 'hi': 'सुरक्षा के लिए यह वॉलेट ब्लॉक है। "समस्या बताएँ" दबाएँ, एक व्यक्ति देखेगा।', 'or': 'ସୁରକ୍ଷା ପାଇଁ ଏହି ୱାଲେଟ୍ ବ୍ଲକ୍ ହୋଇଛି। "ସମସ୍ୟା ଜଣାନ୍ତୁ" ବ୍ୟବହାର କରନ୍ତୁ, ଜଣେ ବ୍ୟକ୍ତି ଦେଖିବେ।'},
  'f_other': {'en': 'Something went wrong. Check the money before paying again, or report the problem.', 'hi': 'कुछ गड़बड़ हुई। दोबारा भुगतान से पहले पैसे जाँच लें, या समस्या बताएँ।', 'or': 'କିଛି ଭୁଲ୍ ହେଲା। ପୁଣି ଦେବା ପୂର୍ବରୁ ଟଙ୍କା ଯାଞ୍ଚ କରନ୍ତୁ, ବା ସମସ୍ୟା ଜଣାନ୍ତୁ।'},
  'btn_report': {'en': 'Report a problem', 'hi': 'समस्या बताएँ', 'or': 'ସମସ୍ୟା ଜଣାନ୍ତୁ'},
  'report_label': {'en': 'What went wrong?', 'hi': 'क्या गड़बड़ हुई?', 'or': 'କ’ଣ ଭୁଲ୍ ହେଲା?'},
  'report_sent': {'en': 'Thank you. A person will look at it.', 'hi': 'धन्यवाद। एक व्यक्ति इसे देखेगा।', 'or': 'ଧନ୍ୟବାଦ। ଜଣେ ବ୍ୟକ୍ତି ଏହା ଦେଖିବେ।'},
  'report_fail': {'en': 'Could not send. Connect to the internet and try again.', 'hi': 'भेज नहीं सके। इंटरनेट से जुड़कर फिर कोशिश करें।', 'or': 'ପଠାଯାଇପାରିଲା ନାହିଁ। ଇଣ୍ଟରନେଟ୍ ସହ ଯୋଗ ଦେଇ ପୁଣି ଚେଷ୍ଟା କରନ୍ତୁ।'},
  'start_wallet': {'en': 'Start your wallet', 'hi': 'अपना वॉलेट शुरू करें', 'or': 'ଆପଣଙ୍କ ୱାଲେଟ୍ ଆରମ୍ଭ କରନ୍ତୁ'},
};
