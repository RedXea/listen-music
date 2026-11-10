import 'package:flutter_test/flutter_test.dart';

import 'package:yandex_music_player/main.dart';

void main() {
  testWidgets('app builds', (tester) async {
    await tester.pumpWidget(const YmApp());
    expect(find.byType(YmApp), findsOneWidget);
  });
}
