import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:fl_clash/core/api/frame_channel.dart';

Uint8List randomBytes(int count) {
  final random = Random.secure();
  return Uint8List.fromList(List.generate(count, (_) => random.nextInt(256)));
}

class ExtensionChannel implements FrameChannel {
  final Socket _socket;
  final _frames = StreamController<Uint8List>.broadcast();
  final _events = StreamController<ChannelEvent>.broadcast();
  final _ready = Completer<void>();
  bool _closed = false;
  ExtensionChannel._(this._socket);

  static Future<ExtensionChannel> connect(String path, String token) async {
    final socket = await Socket.connect(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
      timeout: const Duration(seconds: 3),
    );
    return fromSocket(socket, token);
  }

  static Future<ExtensionChannel> fromSocket(
    Socket socket,
    String token,
  ) async {
    final channel = ExtensionChannel._(socket);
    try {
      channel._read(token);
      await channel._ready.future.timeout(const Duration(seconds: 5));
      return channel;
    } catch (_) {
      await channel.close();
      rethrow;
    }
  }

  void _read(String token) {
    final nonce = randomBytes(16);
    final mac = Hmac(sha256, ascii.encode(token));
    void deliver(Uint8List msg) {
      if (_ready.isCompleted) {
        _frames.add(msg);
        return;
      }
      if (msg.length != 48) {
        throw const FormatException('Invalid VPN handshake');
      }
      List<int> proof(int role) => mac.convert([
        ...ascii.encode('concord-ipc/1'),
        role,
        ...nonce,
        ...msg.take(16),
      ]).bytes;
      final expected = proof(2);
      var mismatch = 0;
      for (var i = 0; i < 32; i++) {
        mismatch |= expected[i] ^ msg[16 + i];
      }
      if (mismatch != 0) {
        throw const FormatException('VPN authentication failed');
      }
      send(proof(1));
      _ready.complete();
    }

    void lost(Object error) {
      if (_closed) return;
      if (!_ready.isCompleted) _ready.completeError(error);
      _events.add(ChannelDisconnected(1, error: error));
      unawaited(close());
    }

    final buffer = BytesBuilder();
    int? size;
    _socket.listen(
      (data) {
        try {
          var offset = 0;
          while (offset < data.length) {
            final end = min(data.length, offset + (size ?? 4) - buffer.length);
            buffer.add(Uint8List.sublistView(data, offset, end));
            offset = end;
            if (size == null && buffer.length == 4) {
              size = ByteData.sublistView(
                buffer.takeBytes(),
              ).getUint32(0, Endian.little);
              if (size == 0 ||
                  size! > 67108864 ||
                  (!_ready.isCompleted && size != 48)) {
                throw const FormatException('Invalid VPN frame length');
              }
            } else if (buffer.length == size) {
              deliver(buffer.takeBytes());
              size = null;
            }
          }
        } catch (error) {
          lost(error);
        }
      },
      onError: lost,
      onDone: () => lost(StateError('VPN extension disconnected')),
      cancelOnError: true,
    );
    _socket.done.catchError((Object error) {
      lost(error);
    });
    send(nonce);
  }

  @override
  Stream<Uint8List> get frames => _frames.stream;
  @override
  Stream<ChannelEvent> get events => _events.stream;
  @override
  int? get generation => _closed ? null : 1;
  @override
  Future<int> waitUntilConnected(Duration timeout) async {
    await _ready.future.timeout(timeout);
    if (_closed) throw StateError('VPN closed');
    return 1;
  }

  @override
  void send(List<int> frame) {
    if (_closed) throw StateError('VPN closed');
    final header = ByteData(4)..setUint32(0, frame.length, Endian.little);
    _socket
      ..add(header.buffer.asUint8List())
      ..add(frame);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _socket.destroy();
    await _frames.close();
    await _events.close();
  }
}
