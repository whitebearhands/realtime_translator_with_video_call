import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

import 'token.dart';

/// 웹(시청자) 화면: 송출자의 영상을 재생하고 하단에 번역 자막을 표시한다.
/// 원음(상대 음성)은 기본 음소거 — 같은 공간 테스트 시 하울링 방지용.
class ViewerPage extends StatefulWidget {
  const ViewerPage({super.key});

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  Room? _room;
  EventsListener<RoomEvent>? _listener;
  bool _busy = false;
  String? _error;
  // Agent(번역봇)가 보내는 데이터 메시지로 갱신되는 자막.
  String _subtitle = '';
  bool _subtitleFinal = true; // 확정 자막인지(아니면 중간 결과인지)
  // 원음(상대 음성) 음소거 — 기본 ON(하울링 방지). 끄면 상대 음성이 들린다.
  bool _audioMuted = true;

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final info = await fetchJoinInfo(identity: 'web-viewer', name: '시청자(웹)');
      final room = Room();
      await room.connect(info.url, info.token);
      room.addListener(_onRoomUpdate);
      final listener = room.createListener()
        ..on<DataReceivedEvent>(_onData);
      setState(() {
        _room = room;
        _listener = listener;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    _room?.removeListener(_onRoomUpdate);
    await _listener?.dispose();
    await _room?.disconnect();
    setState(() {
      _room = null;
      _listener = null;
      _subtitle = '';
    });
  }

  void _onRoomUpdate() {
    _applyAudioPreference();
    setState(() {});
  }

  /// Agent 가 보낸 자막 데이터 메시지 처리.
  void _onData(DataReceivedEvent event) {
    if (event.topic != 'subtitle') return;
    try {
      final map = jsonDecode(utf8.decode(event.data)) as Map<String, dynamic>;
      final text = (map['text'] as String?) ?? '';
      final isFinal = (map['isFinal'] as bool?) ?? true;
      setState(() {
        _subtitle = text;
        _subtitleFinal = isFinal;
      });
    } catch (_) {
      // 잘못된 페이로드는 무시
    }
  }

  /// 원격 오디오 송출을 음소거 설정에 맞춰 켜고 끈다(이 시청자에게만 적용).
  void _applyAudioPreference() {
    final participants = _room?.remoteParticipants.values;
    if (participants == null) return;
    for (final p in participants) {
      for (final pub in p.audioTrackPublications) {
        if (_audioMuted) {
          pub.disable();
        } else {
          pub.enable();
        }
      }
    }
  }

  void _toggleMute() {
    setState(() => _audioMuted = !_audioMuted);
    _applyAudioPreference();
  }

  @override
  void dispose() {
    _room?.removeListener(_onRoomUpdate);
    _listener?.dispose();
    _room?.disconnect();
    super.dispose();
  }

  /// 첫 번째 원격 참가자의 비디오 트랙(구독 완료된 것)을 찾는다.
  VideoTrack? get _remoteVideo {
    final participants = _room?.remoteParticipants.values;
    if (participants == null) return null;
    for (final p in participants) {
      for (final pub in p.videoTrackPublications) {
        if (pub.subscribed && pub.track != null) return pub.track;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final connected = _room != null;
    final video = _remoteVideo;
    return Scaffold(
      appBar: AppBar(
        title: const Text('시청자 (웹) · 한국어 → 영어'),
        actions: [
          if (connected)
            IconButton(
              onPressed: _toggleMute,
              tooltip: _audioMuted ? '원음 듣기' : '원음 음소거',
              icon: Icon(_audioMuted ? Icons.volume_off : Icons.volume_up),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextButton.icon(
              onPressed: _busy ? null : (connected ? _disconnect : _connect),
              icon: Icon(connected ? Icons.call_end : Icons.login,
                  color: connected ? Colors.red : Colors.green),
              label: Text(connected ? '나가기' : '입장'),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black,
              child: video != null
                  ? VideoTrackRenderer(video)
                  : Center(
                      child: Text(
                        connected ? '상대방 영상 대기 중...' : '입장 버튼을 눌러 연결하세요',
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
          // 자막 오버레이 (하단)
          Positioned(
            left: 0,
            right: 0,
            bottom: 40,
            child: Center(
              child: _SubtitleBox(text: _subtitle, isFinal: _subtitleFinal),
            ),
          ),
        ],
      ),
    );
  }
}

class _SubtitleBox extends StatelessWidget {
  const _SubtitleBox({required this.text, required this.isFinal});
  final String text;
  final bool isFinal;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    // 중간 결과는 살짝 흐리게/기울임으로, 확정 결과는 또렷하게 표시한다.
    return Container(
      constraints: const BoxConstraints(maxWidth: 900),
      margin: const EdgeInsets.symmetric(horizontal: 24),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: isFinal ? 0.65 : 0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: isFinal ? Colors.white : Colors.white70,
          fontSize: 26,
          height: 1.3,
          fontWeight: FontWeight.w600,
          fontStyle: isFinal ? FontStyle.normal : FontStyle.italic,
        ),
      ),
    );
  }
}
