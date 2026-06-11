import 'package:flutter/foundation.dart';

/// 토큰 서버 주소.
/// - 웹 / iOS 시뮬레이터 / 데스크톱: localhost 사용 가능
/// - Android 에뮬레이터: 호스트의 localhost는 10.0.2.2 로 접근
/// - 실제 단말: PC의 LAN IP 로 지정 (예: http://192.168.0.10:3000)
/// 실행 시 재정의: --dart-define=TOKEN_SERVER=http://192.168.0.10:3000
String get tokenServerUrl {
  const fromEnv = String.fromEnvironment('TOKEN_SERVER');
  if (fromEnv.isNotEmpty) return fromEnv;
  if (kIsWeb) return 'http://localhost:3000';
  if (defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:3000';
  }
  return 'http://localhost:3000';
}

/// POC 에서는 고정 방 하나만 사용.
const String kRoomName = 'beauty-room';
