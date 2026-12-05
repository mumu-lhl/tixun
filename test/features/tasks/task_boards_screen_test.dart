import "dart:io";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tixun/app/app.dart";
import "package:tixun/app/controller.dart";
import "package:tixun/core/ai/chat_provider.dart";
import "package:tixun/core/database/database.dart";
import "package:tixun/core/platform/attachment_store.dart";
import "package:tixun/core/platform/key_store.dart";

void main() {
  testWidgets(
    "TaskBoardsScreen switches boards, toggles status icons, and expands subtasks",
    (tester) async {
      late Directory root;
      late AppController c;
      late String board1Id;
      late String board2Id;
      late String parentId;
      late String childId;

      await tester.runAsync(() async {
        root = await Directory.systemTemp.createTemp("tasks-screen");
        c = AppController(
          AppDatabase.memory(),
          AttachmentStore(root),
          MemoryKeyStore(),
          MockChatProvider(),
        );
        await c.initialize(seed: false);
        board1Id = await c.tasks.saveBoard(title: "首考复习");
        board2Id = await c.tasks.saveBoard(title: "查漏补缺");
        parentId = await c.tasks.createTask(boardId: board1Id, title: "电磁学");
        childId = await c.tasks.createTask(
          boardId: board1Id,
          parentId: parentId,
          title: "法拉第定律",
        );
        await c.tasks.createTask(boardId: board2Id, title: "实验误差分析");
      });

      final scope = ProviderContainer(
        overrides: [appControllerProvider.overrideWith((_) => c)],
      );
      addTearDown(() async {
        scope.dispose();
        await tester.runAsync(() async {
          c.dispose();
          await c.db.close();
          if (await root.exists()) await root.delete(recursive: true);
        });
      });

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        UncontrolledProviderScope(container: scope, child: const TixunApp()),
      );
      await tester.pumpAndSettle();

      // Open Task Boards from dashboard.
      await tester.ensureVisible(find.byKey(const Key("open-tasks")));
      await tester.tap(find.byKey(const Key("open-tasks")));
      await tester.pumpAndSettle();

      // Switch to first board explicitly and check tree.
      await tester.tap(find.byKey(Key("task-board-chip-$board1Id")));
      await tester.pumpAndSettle();
      expect(find.text("电磁学"), findsOneWidget);
      expect(find.text("法拉第定律"), findsOneWidget);
      expect(find.text("0/1"), findsOneWidget);

      // Cycle child task status: todo -> in_progress -> done.
      await tester.tap(find.byKey(Key("task-status-$childId")));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.timelapse), findsNWidgets(2));

      await tester.tap(find.byKey(Key("task-status-$childId")));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle), findsNWidgets(2));
      expect(find.text("1/1"), findsOneWidget);

      // Collapse parent task hides child.
      await tester.tap(find.byKey(Key("task-expand-$parentId")));
      await tester.pumpAndSettle();
      expect(find.text("法拉第定律"), findsNothing);

      // Switch to second board.
      await tester.tap(find.byKey(Key("task-board-chip-$board2Id")));
      await tester.pumpAndSettle();
      expect(find.text("实验误差分析"), findsOneWidget);
      expect(find.text("电磁学"), findsNothing);

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pumpAndSettle();
    },
  );
}
