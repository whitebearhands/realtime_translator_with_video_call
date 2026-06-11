import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';

import 'token.dart';

/// 모바일(송출자) 화면: 카메라+마이크를 방에 publish 한다.
class PublisherPage extends StatefulWidget {
  const PublisherPage({super.key});

  @override
  State<PublisherPage> createState() => _PublisherPageState();
}

class _PublisherPageState extends State<PublisherPage> {
  Room? _room;
  bool _busy = false;
  String? _error;

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await [Permission.camera, Permission.microphone].request();
      final info = await fetchJoinInfo(identity: 'app-speaker', name: '화자(앱)');
      final room = Room();
      await room.connect(info.url, info.token);
      await room.localParticipant!.setCameraEnabled(true);
      // 노이즈 억제·에코 제거·자동 음량·고역통과 필터를 명시적으로 켜서
      // STT 정확도를 높인다. (크로스 디바이스 하울링은 음향 루프라 이걸로는 못 잡음)
      await room.localParticipant!.setMicrophoneEnabled(
        true,
        audioCaptureOptions: const AudioCaptureOptions(
          noiseSuppression: true,
          echoCancellation: true,
          autoGainControl: true,
          highPassFilter: true,
        ),
      );
      room.addListener(_onRoomUpdate);
      setState(() => _room = room);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    _room?.removeListener(_onRoomUpdate);
    await _room?.disconnect();
    setState(() => _room = null);
  }

  void _onRoomUpdate() => setState(() {});

  @override
  void dispose() {
    _room?.removeListener(_onRoomUpdate);
    _room?.disconnect();
    super.dispose();
  }

  VideoTrack? get _localVideo {
    final pubs = _room?.localParticipant?.videoTrackPublications;
    if (pubs == null || pubs.isEmpty) return null;
    return pubs.first.track;
  }

  @override
  Widget build(BuildContext context) {
    final connected = _room != null;
    return Scaffold(
      appBar: AppBar(title: const Text('송출자 (앱)')),
      body: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black,
              child: _localVideo != null
                  ? VideoTrackRenderer(_localVideo!)
                  : Center(
                      child: Text(
                        connected ? '카메라 준비 중...' : '연결되지 않음',
                        style: const TextStyle(color: Colors.white54),
                      ),
                    ),
            ),
          ),
          if (_error != null)
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Material(
                color: Colors.red.shade900,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_error!,
                      style: const TextStyle(color: Colors.white)),
                ),
              ),
            ),
          Positioned(
            bottom: 32,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton.icon(
                onPressed: _busy
                    ? null
                    : (connected ? _disconnect : _connect),
                icon: Icon(connected ? Icons.call_end : Icons.videocam),
                label: Text(connected ? '통화 종료' : '통화 시작'),
                style: FilledButton.styleFrom(
                  backgroundColor: connected ? Colors.red : Colors.green,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 28, vertical: 14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
