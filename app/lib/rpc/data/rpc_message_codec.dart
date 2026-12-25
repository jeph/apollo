import 'dart:convert';
import 'dart:typed_data';

// JSON escapes control characters, so this byte never occurs inside it.
const _dataSeparator = 0;
const _dataField = 'data';
const _bodyFields = ['params', 'result'];

Uint8List encodeRpcMessage(Object? message) {
  if (message is! Map) return utf8.encode(jsonEncode(message));
  for (final name in _bodyFields) {
    if (message[name]
        case {_dataField: final Uint8List data} &&
            final Map<Object?, Object?> body) {
      final described = {
        ...message,
        name: {...body}..remove(_dataField),
      };
      return (BytesBuilder(copy: false)
            ..add(utf8.encode(jsonEncode(described)))
            ..addByte(_dataSeparator)
            ..add(data))
          .takeBytes();
    }
  }
  return utf8.encode(jsonEncode(message));
}

Object? decodeRpcMessage(Uint8List message) {
  final end = message.indexOf(_dataSeparator);
  if (end < 0) return jsonDecode(utf8.decode(message));
  final decoded = jsonDecode(
    utf8.decode(Uint8List.sublistView(message, 0, end)),
  );
  const stray = FormatException('Data without a message to belong to');
  if (decoded is! Map<String, dynamic>) throw stray;
  for (final name in _bodyFields) {
    if (decoded[name] case final Map<String, dynamic> body) {
      body[_dataField] = Uint8List.sublistView(message, end + 1);
      return decoded;
    }
  }
  throw stray;
}
