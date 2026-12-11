import 'package:flutter_test/flutter_test.dart';
import 'package:offline_pay/risk.dart';
import 'risk_vectors.dart';

void main() {
  test('phone risk score equals the server (agent.py) score', () {
    for (final v in riskVectors) {
      final r = scoreRisk(v[0] as int, v[1] as int, v[2] as int, v[3] as int, v[4] as int);
      expect((r.score - (v[5] as double)).abs() < 1e-9, true,
          reason: 'vector $v got ${r.score}');
      expect(r.reasons, (v[6] as List).cast<String>(), reason: 'reasons for $v');
    }
  });
  test('small normal payment is not flagged, big round one is', () {
    expect(scoreRisk(30, 1000, 200, 400, 10).review, false);
    expect(scoreRisk(500, 500, 500, 500, 1).review, true);
  });
}
