/// Platform-independent pure Dart detection engine package for Sigoura.
///
/// Implements bounded offline URL/IDNA/PSL/UTS #39 analysis,
/// exact-host and authorized-subdomain registry matching, Greek/Greeklish/
/// English social engineering rules, conservative risk aggregation, and
/// worker-Isolate timeout/cancellation with streaming HIGH_RISK preservation.
library sigoura_engine;

export 'src/assets/confusables.dart';
export 'src/assets/psl.dart';
export 'src/assets/registry.dart';
export 'src/assets/ruleset.dart';
export 'src/assets/sha256.dart';
export 'src/engine.dart';
export 'src/models.dart';
export 'src/text/prose_normalizer.dart';
export 'src/url/url_analyzer.dart';
