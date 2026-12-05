import "package:dio/dio.dart";
import "package:flutter_test/flutter_test.dart";
import "package:tixun/core/ai/study_tools.dart";
import "package:tixun/core/database/database.dart";
import "package:tixun/core/platform/attachment_store.dart";
import "package:tixun/features/library/study_store.dart";
import "package:tixun/features/tasks/task_store.dart";

import "dart:convert";
import "dart:io";

void main() {
  late AppDatabase db;
  late TaskStore store;

  setUp(() {
    db = AppDatabase.memory();
    store = TaskStore(db);
  });

  tearDown(() async {
    store.dispose();
    await db.close();
  });

  test("supports multiple boards and cascades board deletion", () async {
    final b1 = await store.saveBoard(
      title: "首考知识点梳理",
      subject: "物理",
      notes: "下个月首考",
    );
    final b2 = await store.saveBoard(title: "查漏补缺", subject: "化学");
    await store.createTask(boardId: b1, title: "力学");
    await store.createTask(boardId: b2, title: "有机化学", status: taskDone);

    final summaries = await store.listBoardSummaries();
    expect(summaries.length, 2);
    expect(
      summaries.map((s) => s.board.title),
      containsAll(["首考知识点梳理", "查漏补缺"]),
    );

    await store.deleteBoard(b1);
    final remaining = await store.listBoardSummaries();
    expect(remaining.single.board.id, b2);
    expect(remaining.single.doneTasks, 1);
  });

  test(
    "aggregates parent status and supports manual parent completion",
    () async {
      final boardId = await store.createBoardWithTasks(
        title: "首考复习",
        tasks: const [
          TaskSeed(
            title: "电磁学",
            children: [
              TaskSeed(title: "库仑定律"),
              TaskSeed(
                title: "电磁感应",
                children: [
                  TaskSeed(title: "法拉第定律"),
                  TaskSeed(title: "楞次定律"),
                ],
              ),
            ],
          ),
        ],
      );

      final initial = (await store.boardDetail(boardId)).tasks;
      final root = initial.firstWhere((t) => t.title == "电磁学");
      final coulomb = initial.firstWhere((t) => t.title == "库仑定律");
      final induction = initial.firstWhere((t) => t.title == "电磁感应");
      final faraday = initial.firstWhere((t) => t.title == "法拉第定律");
      final lenz = initial.firstWhere((t) => t.title == "楞次定律");

      expect(root.status, taskTodo);
      expect(induction.status, taskTodo);

      // Completing one leaf moves ancestors to in_progress.
      await store.setTaskStatus(faraday.id, taskDone);
      var after = {
        for (final t in (await store.boardDetail(boardId)).tasks) t.id: t,
      };
      expect(after[induction.id]!.status, taskInProgress);
      expect(after[root.id]!.status, taskInProgress);

      // Completing sibling leaf completes intermediate parent, root still in_progress.
      await store.setTaskStatus(lenz.id, taskDone);
      after = {
        for (final t in (await store.boardDetail(boardId)).tasks) t.id: t,
      };
      expect(after[induction.id]!.status, taskDone);
      expect(after[root.id]!.status, taskInProgress);

      // Reopening a leaf moves ancestors back to in_progress.
      await store.setTaskStatus(lenz.id, taskTodo);
      after = {
        for (final t in (await store.boardDetail(boardId)).tasks) t.id: t,
      };
      expect(after[induction.id]!.status, taskInProgress);

      // Manual completion of root cascades to all unfinished descendants.
      await store.setTaskStatus(root.id, taskDone);
      after = {
        for (final t in (await store.boardDetail(boardId)).tasks) t.id: t,
      };
      expect(after[root.id]!.status, taskDone);
      expect(after[coulomb.id]!.status, taskDone);
      expect(after[induction.id]!.status, taskDone);
      expect(after[lenz.id]!.status, taskDone);
    },
  );

  test(
    "prevents parent cycles and recomputes parent after child delete",
    () async {
      final boardId = await store.saveBoard(title: "数学");
      final parentId = await store.createTask(boardId: boardId, title: "函数");
      final child1 = await store.createTask(
        boardId: boardId,
        parentId: parentId,
        title: "单调性",
        status: taskDone,
      );
      final child2 = await store.createTask(
        boardId: boardId,
        parentId: parentId,
        title: "奇偶性",
        status: taskTodo,
      );

      await expectLater(
        store.updateTask(id: parentId, parentId: child1, updateParent: true),
        throwsFormatException,
      );

      await store.deleteTask(child2);
      final detail = await store.boardDetail(boardId);
      final parent = detail.tasks.firstWhere((t) => t.id == parentId);
      expect(parent.status, taskDone);
    },
  );

  test("AI task tools enforce read-only vs user-confirmed writes", () async {
    final dir = await Directory.systemTemp.createTemp("task-tools-test");
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final study = StudyStore(db, AttachmentStore(dir));
    addTearDown(study.dispose);
    await db
        .into(db.chatSessions)
        .insert(
          ChatSessionsCompanion.insert(
            id: "s1",
            title: "Task test",
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );

    var approve = false;
    final confirmations = <String>[];
    final runner = StudyToolRunner(
      study,
      sessionId: "s1",
      runId: "r1",
      authorized: true,
      confirm: (name, args) async {
        confirmations.add(name);
        return approve;
      },
    );

    // Rejected create_task_board must not persist anything.
    final rejected = await runner.execute(
      ToolCall(
        "c1",
        "create_task_board",
        jsonEncode({
          "title": "未确认计划",
          "tasks": [
            {"title": "任务A"},
          ],
        }),
      ),
      CancelToken(),
    );
    expect(rejected["ok"], false);
    expect(confirmations, ["create_task_board"]);
    expect(await store.listBoardSummaries(), isEmpty);

    // Approved create_task_board creates board and nested tasks.
    approve = true;
    final created = await runner.execute(
      ToolCall(
        "c2",
        "create_task_board",
        jsonEncode({
          "title": "首考梳理",
          "subject": "物理",
          "tasks": [
            {
              "title": "力学",
              "children": [
                {"title": "牛顿定律"},
                {"title": "动量守恒"},
              ],
            },
          ],
        }),
      ),
      CancelToken(),
    );
    expect(created["ok"], true);
    final boardId = created["id"] as String;

    // Read tools do not ask for confirmation.
    confirmations.clear();
    final listResult = await runner.execute(
      const ToolCall("c3", "list_task_boards", "{}"),
      CancelToken(),
    );
    expect(listResult["ok"], true);
    expect((listResult["boards"] as List).length, 1);
    expect(confirmations, isEmpty);

    final boardResult = await runner.execute(
      ToolCall("c4", "get_task_board", jsonEncode({"board_id": boardId})),
      CancelToken(),
    );
    expect(boardResult["ok"], true);
    final tasks = boardResult["tasks"] as List;
    final newtonId = ((tasks.first as Map)["children"] as List).first["id"];

    // Approved update_tasks updates status and aggregates parent.
    final updated = await runner.execute(
      ToolCall(
        "c5",
        "update_tasks",
        jsonEncode({
          "updates": [
            {"id": newtonId, "status": "done"},
          ],
        }),
      ),
      CancelToken(),
    );
    expect(updated["ok"], true);
    final detail = await store.boardDetail(boardId);
    final root = detail.tasks.firstWhere((t) => t.parentId == null);
    expect(root.status, taskInProgress);
  });
}
