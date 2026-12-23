/// version_checker の client と admin がやりとりする JSON の型。
///
/// Flutter にも、版の調べ方（version_checker_core）にも依存しない。
library;

export 'src/api.dart';
export 'src/catalog.dart';
export 'src/envelope.dart';
export 'src/host_info.dart';
export 'src/json.dart' show JsonReader, ProtocolFormatException;
export 'src/message.dart';
export 'src/model.dart';
export 'src/version_compare.dart';
