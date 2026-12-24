import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/widgets/widgets.dart';
import 'package:tday/features/timeline/presentation/timeline_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: TdayTheme.light,
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'TdayAttachmentThumbnail renders +N badge and opens swipeable viewer on tap',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Center(
            child: TdayAttachmentThumbnail(
              paths: ['/nope/a.jpg', '/nope/b.mp4'],
            ),
          ),
        ),
      );

      expect(find.text('+1'), findsOneWidget);
      await tester.tap(find.byType(TdayAttachmentThumbnail));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.byTooltip('닫기'), findsOneWidget);

      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets('TdayAttachmentThumbnail renders nothing when paths is empty', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const TdayAttachmentThumbnail(paths: [])));
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets(
    'TimelineScreen shows TdayAttachmentThumbnail on right of block with photos at 390x844',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fixedNow = DateTime.utc(2026, 12, 12, 10, 0);
      final store = TdayStore(clock: () => fixedNow);
      final target = store.activities.first;
      store.upsertActivity(target.copyWith(photoPaths: ['/nope/a.jpg']));

      await tester.pumpTday(
        store: store,
        _wrap(TimelineScreen(clock: () => fixedNow)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TdayAttachmentThumbnail), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
