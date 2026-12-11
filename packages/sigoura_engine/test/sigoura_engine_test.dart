import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

void main() {
  group('SigouraEngine placeholder compatibility', () {
    const SigouraEngine engine = SigouraEngine.placeholder();

    test('exposes explicit unimplemented placeholder metadata', () {
      expect(SigouraEngine.currentMetadata.engineVersion, '0.1.0-phase1a');
      expect(SigouraEngine.currentMetadata.isAnalysisImplemented, isFalse);
    });

    test(
      'always returns conservative CAUTION and never reassuring results',
      () {
        final List<String> syntheticInputs = <String>[
          '',
          '   ',
          'Synthetic benign text for Phase 1A check.',
          'https://synthetic-example.invalid/login',
        ];

        for (final String input in syntheticInputs) {
          final AnalysisResult result = engine.analyze(
            AnalysisRequest(rawText: input),
          );
          expect(result.riskLevel, RiskLevel.caution);
          expect(result.riskLevel, isNot(RiskLevel.noIndicatorsDetected));
          expect(result.isOfflineOnly, isTrue);
          expect(result.isPartialAnalysis, isTrue);
          expect(result.metadata.isAnalysisImplemented, isFalse);
          expect(
            result.unavailableVerifications.map((EvidenceItem e) => e.ruleId),
            containsAll(<String>[
              'ENGINE_NOT_IMPLEMENTED_PHASE_1A',
              'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
            ]),
          );
        }
      },
    );
  });
}
