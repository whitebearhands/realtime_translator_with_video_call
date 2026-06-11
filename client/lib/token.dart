import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';

/// 토큰 서버에서 받은 LiveKit 접속 정보.
class JoinInfo {
  JoinInfo(this.url, this.token);
  final String url;
  final String token;
}

/// token-server 의 GET /token 을 호출해 방 접속 정보를 가져온다.
Future<JoinInfo> fetchJoinInfo({required String identity, String? name}) async {
  final uri = Uri.parse('$tokenServerUrl/token').replace(queryParameters: {
    'room': kRoomName,
    'identity': identity,
    'name': ?name,
  });
  final res = await http.get(uri);
  if (res.statusCode != 200) {
    throw Exception('토큰 요청 실패: ${res.statusCode} ${res.body}');
  }
  final data = jsonDecode(res.body) as Map<String, dynamic>;
  return JoinInfo(data['url'] as String, data['token'] as String);
}
