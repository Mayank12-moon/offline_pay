// Same scoring as server/agent.py, so the shop's phone can warn offline.
// It only warns. The shop owner decides, and the server's human reviewers decide later.
import 'dart:math';
import 'risk_model.dart';

const List<String> riskFeatures = [
  'amount_ratio', 'day_ratio', 'total_ratio', 'round_amount',
  'near_cap', 'new_wallet', 'burst', 'many_shops'
];

class Risk {
  Risk(this.score, this.reasons);
  final double score;
  final List<String> reasons; // feature codes, strongest first
  bool get review => score >= riskReviewAt;
  bool get high => score >= riskHighAt;
}

List<double> riskInputs(int amount, int loaded, int daySpent, int totalSpent, int seq) {
  final l = max(loaded, 1);
  return [
    min(amount / l, 1.0),
    min(daySpent / 1000.0, 1.0),
    min(totalSpent / l, 1.0),
    (amount >= 100 && amount % 100 == 0) ? 1.0 : 0.0,
    amount >= 0.9 * 500 ? 1.0 : 0.0,
    seq <= 2 ? 1.0 : 0.0,
    0.0, // burst: only the server can see this
    0.0, // many_shops: only the server can see this
  ];
}

double _sigmoid(double z) => 1.0 / (1.0 + exp(-max(-30.0, min(30.0, z))));

Risk scoreRisk(int amount, int loaded, int daySpent, int totalSpent, int seq) {
  final x = riskInputs(amount, loaded, daySpent, totalSpent, seq);
  final contrib = [for (var i = 0; i < x.length; i++) riskWeights[i] * x[i]];
  final p = _sigmoid(contrib.reduce((a, b) => a + b) + riskBias);
  final order = List<int>.generate(x.length, (i) => i)
    ..sort((a, b) => contrib[b].compareTo(contrib[a]));
  final reasons = [
    for (final i in order)
      if (contrib[i] > 0.4) riskFeatures[i]
  ].take(3).toList();
  return Risk(p, reasons);
}
