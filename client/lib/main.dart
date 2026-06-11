import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'publisher_page.dart';
import 'viewer_page.dart';

void main() {
  runApp(const BeautyApp());
}

class BeautyApp extends StatelessWidget {
  const BeautyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Beauty 실시간 번역 통화',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      // 웹 = 시청자(자막 표시), 그 외(모바일) = 송출자
      home: kIsWeb ? const ViewerPage() : const PublisherPage(),
    );
  }
}
