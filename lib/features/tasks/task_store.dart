import "package:drift/drift.dart";
import "package:uuid/uuid.dart";

import "../../core/database/database.dart";
import "../../core/database/database_notifier.dart";

const taskTodo = "todo";
const taskInProgress = "in_progress";
const taskDone = "done";
const taskStatuses = {taskTodo, taskInProgress, taskDone};

class TaskSeed {
  const TaskSeed({
    required this.title,
    this.notes = "",
    this.status = taskTodo,
    this.children = const [],
  });

  final String title;
  final String notes;
  final String status;
  final List<TaskSeed> children;
}

class TaskPatch {
  const TaskPatch({
    required this.id,
    this.title,
    this.notes,
    this.status,
    this.parentId,
    this.updateParent = false,
  });

  final String id;
  final String? title;
  final String? notes;
  final String? status;
  final String? parentId;
  final bool updateParent;
}

class TaskBoardSummary {
  const TaskBoardSummary({
    required this.board,
    required this.totalTasks,
    required this.doneTasks,
    required this.inProgressTasks,
  });

  final TaskBoard board;
  final int totalTasks;
  final int doneTasks;
  final int inProgressTasks;
}

class TaskStore extends DatabaseNotifier {
  TaskStore(this.db);
  final AppDatabase db;

  Stream<List<TaskBoard>> watchBoards() =>
      (db.select(db.taskBoards)..orderBy([
            (b) => OrderingTerm.desc(b.updatedAt),
            (b) => OrderingTerm.desc(b.createdAt),
            (b) => OrderingTerm.asc(b.id),
          ]))
          .watch();

  Stream<List<StudyTask>> watchTasks(String boardId) =>
      (db.select(db.studyTasks)
            ..where((t) => t.boardId.equals(boardId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.createdAt),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .watch();

  Future<List<TaskBoardSummary>> listBoardSummaries() async {
    final boards =
        await (db.select(db.taskBoards)..orderBy([
              (b) => OrderingTerm.desc(b.updatedAt),
              (b) => OrderingTerm.desc(b.createdAt),
            ]))
            .get();
    final tasks = await db.select(db.studyTasks).get();
    final byBoard = <String, List<StudyTask>>{};
    for (final task in tasks) {
      byBoard.putIfAbsent(task.boardId, () => []).add(task);
    }
    return [
      for (final board in boards)
        () {
          final list = byBoard[board.id] ?? const <StudyTask>[];
          return TaskBoardSummary(
            board: board,
            totalTasks: list.length,
            doneTasks: list.where((t) => t.status == taskDone).length,
            inProgressTasks: list
                .where((t) => t.status == taskInProgress)
                .length,
          );
        }(),
    ];
  }

  Future<({TaskBoard board, List<StudyTask> tasks})> boardDetail(
    String boardId,
  ) async {
    final board = await (db.select(
      db.taskBoards,
    )..where((b) => b.id.equals(boardId))).getSingleOrNull();
    if (board == null) {
      throw const FormatException("Task board not found");
    }
    final tasks =
        await (db.select(db.studyTasks)
              ..where((t) => t.boardId.equals(boardId))
              ..orderBy([
                (t) => OrderingTerm.asc(t.sortOrder),
                (t) => OrderingTerm.asc(t.createdAt),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    return (board: board, tasks: tasks);
  }

  Future<String> saveBoard({
    String? id,
    required String title,
    String subject = "",
    String notes = "",
  }) => runOperation(() async {
    final cleanTitle = title.trim();
    final cleanSubject = subject.trim();
    final cleanNotes = notes.trim();
    if (cleanTitle.isEmpty ||
        cleanTitle.length > 120 ||
        cleanSubject.length > 60 ||
        cleanNotes.length > 2000) {
      throw const FormatException("Invalid task board");
    }
    final now = DateTime.now();
    final key = id ?? const Uuid().v4();
    if (id != null) {
      final existing = await (db.select(
        db.taskBoards,
      )..where((b) => b.id.equals(id))).getSingleOrNull();
      if (existing != null) {
        await (db.update(db.taskBoards)..where((b) => b.id.equals(id))).write(
          TaskBoardsCompanion(
            title: Value(cleanTitle),
            subject: Value(cleanSubject),
            notes: Value(cleanNotes),
            updatedAt: Value(now),
          ),
        );
        changed();
        return key;
      }
    }
    await db
        .into(db.taskBoards)
        .insert(
          TaskBoardsCompanion.insert(
            id: key,
            title: cleanTitle,
            subject: Value(cleanSubject),
            notes: Value(cleanNotes),
            createdAt: now,
            updatedAt: now,
          ),
        );
    changed();
    return key;
  });

  Future<String> createBoardWithTasks({
    required String title,
    String subject = "",
    String notes = "",
    List<TaskSeed> tasks = const [],
  }) => runOperation(() async {
    final cleanTitle = title.trim();
    final cleanSubject = subject.trim();
    final cleanNotes = notes.trim();
    if (cleanTitle.isEmpty ||
        cleanTitle.length > 120 ||
        cleanSubject.length > 60 ||
        cleanNotes.length > 2000) {
      throw const FormatException("Invalid task board");
    }
    final boardId = const Uuid().v4();
    final now = DateTime.now();
    await db.transaction(() async {
      await db
          .into(db.taskBoards)
          .insert(
            TaskBoardsCompanion.insert(
              id: boardId,
              title: cleanTitle,
              subject: Value(cleanSubject),
              notes: Value(cleanNotes),
              createdAt: now,
              updatedAt: now,
            ),
          );
      if (tasks.isNotEmpty) {
        await _insertTaskTree(
          boardId: boardId,
          parentId: null,
          seeds: tasks,
          now: now,
        );
      }
    });
    changed();
    return boardId;
  });

  Future<void> deleteBoard(String id) => runOperation(() async {
    await (db.delete(db.taskBoards)..where((b) => b.id.equals(id))).go();
    changed();
  });

  Future<String> createTask({
    required String boardId,
    String? parentId,
    required String title,
    String notes = "",
    String status = taskTodo,
  }) async {
    final ids = await createTaskTree(
      boardId: boardId,
      parentId: parentId,
      tasks: [TaskSeed(title: title, notes: notes, status: status)],
    );
    return ids.first;
  }

  Future<List<String>> createTaskTree({
    required String boardId,
    String? parentId,
    required List<TaskSeed> tasks,
  }) => runOperation(() async {
    if (tasks.isEmpty) {
      throw const FormatException("At least one task is required");
    }
    final now = DateTime.now();
    late List<String> createdIds;
    await db.transaction(() async {
      final board = await (db.select(
        db.taskBoards,
      )..where((b) => b.id.equals(boardId))).getSingleOrNull();
      if (board == null) {
        throw const FormatException("Task board not found");
      }
      if (parentId != null) {
        final parent =
            await (db.select(db.studyTasks)..where(
                  (t) => t.id.equals(parentId) & t.boardId.equals(boardId),
                ))
                .getSingleOrNull();
        if (parent == null) {
          throw const FormatException("Parent task not found");
        }
      }
      createdIds = await _insertTaskTree(
        boardId: boardId,
        parentId: parentId,
        seeds: tasks,
        now: now,
      );
      if (parentId != null) {
        await _recomputeAncestors(boardId, parentId, now);
      }
      await _touchBoard(boardId, now);
    });
    changed();
    return createdIds;
  });

  Future<void> setTaskStatus(String id, String status) =>
      updateTask(id: id, status: status);

  Future<void> updateTask({
    required String id,
    String? title,
    String? notes,
    String? status,
    String? parentId,
    bool updateParent = false,
  }) => updateTasksBatch([
    TaskPatch(
      id: id,
      title: title,
      notes: notes,
      status: status,
      parentId: parentId,
      updateParent: updateParent,
    ),
  ]);

  Future<void> updateTasksBatch(List<TaskPatch> patches) =>
      runOperation(() async {
        if (patches.isEmpty) {
          throw const FormatException("No task updates provided");
        }
        final now = DateTime.now();
        final touchedBoards = <String>{};
        await db.transaction(() async {
          for (final patch in patches) {
            final current = await (db.select(
              db.studyTasks,
            )..where((t) => t.id.equals(patch.id))).getSingleOrNull();
            if (current == null) {
              throw const FormatException("Task not found");
            }
            if (patch.status != null && !taskStatuses.contains(patch.status)) {
              throw const FormatException("Invalid task status");
            }
            final nextTitle = patch.title?.trim();
            if (nextTitle != null &&
                (nextTitle.isEmpty || nextTitle.length > 200)) {
              throw const FormatException("Invalid task title");
            }
            final nextNotes = patch.notes?.trim();
            if (nextNotes != null && nextNotes.length > 2000) {
              throw const FormatException("Invalid task notes");
            }
            final oldParentId = current.parentId;
            var nextParentId = oldParentId;
            if (patch.updateParent) {
              nextParentId = patch.parentId;
              if (nextParentId != null) {
                final boardTasks =
                    await (db.select(db.studyTasks)
                          ..where((t) => t.boardId.equals(current.boardId)))
                        .get();
                if (!boardTasks.any((t) => t.id == nextParentId)) {
                  throw const FormatException("Parent task not found");
                }
                if (_wouldCreateCycle(boardTasks, current.id, nextParentId)) {
                  throw const FormatException(
                    "Parent task cannot form a cycle",
                  );
                }
              }
            }
            await (db.update(
              db.studyTasks,
            )..where((t) => t.id.equals(current.id))).write(
              StudyTasksCompanion(
                title: nextTitle == null
                    ? const Value.absent()
                    : Value(nextTitle),
                notes: nextNotes == null
                    ? const Value.absent()
                    : Value(nextNotes),
                status: patch.status == null
                    ? const Value.absent()
                    : Value(patch.status!),
                parentId: patch.updateParent
                    ? Value(nextParentId)
                    : const Value.absent(),
                updatedAt: Value(now),
              ),
            );
            // Manual completion of a parent task cascades to unfinished
            // descendants so the tree stays consistent.
            if (patch.status == taskDone) {
              await _markDescendantsDone(current.boardId, current.id, now);
            }
            if (patch.updateParent && oldParentId != nextParentId) {
              await _recomputeAncestors(current.boardId, oldParentId, now);
            }
            await _recomputeAncestors(current.boardId, nextParentId, now);
            touchedBoards.add(current.boardId);
          }
          for (final boardId in touchedBoards) {
            await _touchBoard(boardId, now);
          }
        });
        changed();
      });

  Future<void> deleteTask(String id) => deleteTasksBatch([id]);

  Future<void> deleteTasksBatch(List<String> ids) => runOperation(() async {
    if (ids.isEmpty) return;
    final now = DateTime.now();
    await db.transaction(() async {
      final touchedBoards = <String>{};
      final parentsToRecompute = <(String boardId, String parentId)>[];
      for (final id in ids) {
        final target = await (db.select(
          db.studyTasks,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        if (target == null) continue;
        final boardTasks = await (db.select(
          db.studyTasks,
        )..where((t) => t.boardId.equals(target.boardId))).get();
        final toDelete = _collectSubtreeIds(boardTasks, target.id);
        await (db.delete(
          db.studyTasks,
        )..where((t) => t.id.isIn(toDelete))).go();
        touchedBoards.add(target.boardId);
        if (target.parentId != null) {
          parentsToRecompute.add((target.boardId, target.parentId!));
        }
      }
      for (final (boardId, parentId) in parentsToRecompute) {
        await _recomputeAncestors(boardId, parentId, now);
      }
      for (final boardId in touchedBoards) {
        await _touchBoard(boardId, now);
      }
    });
    changed();
  });

  Future<List<String>> _insertTaskTree({
    required String boardId,
    required String? parentId,
    required List<TaskSeed> seeds,
    required DateTime now,
  }) async {
    final existing =
        await (db.select(db.studyTasks)..where(
              (t) =>
                  t.boardId.equals(boardId) &
                  (parentId == null
                      ? t.parentId.isNull()
                      : t.parentId.equals(parentId)),
            ))
            .get();
    var nextOrder = existing.isEmpty
        ? 0
        : existing.map((t) => t.sortOrder).reduce((a, b) => a > b ? a : b) + 1;
    final ids = <String>[];
    for (final seed in seeds) {
      final cleanTitle = seed.title.trim();
      final cleanNotes = seed.notes.trim();
      if (cleanTitle.isEmpty ||
          cleanTitle.length > 200 ||
          cleanNotes.length > 2000 ||
          !taskStatuses.contains(seed.status)) {
        throw const FormatException("Invalid task");
      }
      final id = const Uuid().v4();
      final effectiveStatus = seed.children.isEmpty
          ? seed.status
          : _deriveStatusFromSeeds(seed.children);
      await db
          .into(db.studyTasks)
          .insert(
            StudyTasksCompanion.insert(
              id: id,
              boardId: boardId,
              parentId: Value(parentId),
              title: cleanTitle,
              notes: Value(cleanNotes),
              status: Value(effectiveStatus),
              sortOrder: Value(nextOrder++),
              createdAt: now,
              updatedAt: now,
            ),
          );
      ids.add(id);
      if (seed.children.isNotEmpty) {
        await _insertTaskTree(
          boardId: boardId,
          parentId: id,
          seeds: seed.children,
          now: now,
        );
      }
    }
    return ids;
  }

  String _deriveStatusFromSeeds(List<TaskSeed> children) {
    final childStatuses = [
      for (final child in children)
        child.children.isEmpty
            ? child.status
            : _deriveStatusFromSeeds(child.children),
    ];
    if (childStatuses.every((s) => s == taskDone)) return taskDone;
    if (childStatuses.every((s) => s == taskTodo)) return taskTodo;
    return taskInProgress;
  }

  bool _wouldCreateCycle(
    List<StudyTask> boardTasks,
    String taskId,
    String newParentId,
  ) {
    final byId = {for (final t in boardTasks) t.id: t};
    String? cursor = newParentId;
    final visited = <String>{};
    while (cursor != null) {
      if (cursor == taskId) return true;
      if (!visited.add(cursor)) return true;
      cursor = byId[cursor]?.parentId;
    }
    return false;
  }

  Set<String> _collectSubtreeIds(List<StudyTask> boardTasks, String rootId) {
    final childrenByParent = <String, List<String>>{};
    for (final t in boardTasks) {
      if (t.parentId != null) {
        childrenByParent.putIfAbsent(t.parentId!, () => []).add(t.id);
      }
    }
    final result = <String>{};
    final stack = <String>[rootId];
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      if (!result.add(current)) continue;
      stack.addAll(childrenByParent[current] ?? const []);
    }
    return result;
  }

  Future<void> _markDescendantsDone(
    String boardId,
    String rootId,
    DateTime now,
  ) async {
    final boardTasks = await (db.select(
      db.studyTasks,
    )..where((t) => t.boardId.equals(boardId))).get();
    final subtree = _collectSubtreeIds(boardTasks, rootId)..remove(rootId);
    if (subtree.isEmpty) return;
    await (db.update(db.studyTasks)..where(
          (t) => t.id.isIn(subtree) & t.status.equals(taskDone).not(),
        ))
        .write(
          StudyTasksCompanion(status: Value(taskDone), updatedAt: Value(now)),
        );
  }

  Future<void> _recomputeAncestors(
    String boardId,
    String? startParentId,
    DateTime now,
  ) async {
    if (startParentId == null) return;
    final boardTasks = await (db.select(
      db.studyTasks,
    )..where((t) => t.boardId.equals(boardId))).get();
    final byId = {for (final t in boardTasks) t.id: t};
    final childrenByParent = <String, List<StudyTask>>{};
    for (final t in boardTasks) {
      if (t.parentId != null) {
        childrenByParent.putIfAbsent(t.parentId!, () => []).add(t);
      }
    }
    String? cursor = startParentId;
    final visited = <String>{};
    while (cursor != null && visited.add(cursor)) {
      final parent = byId[cursor];
      if (parent == null) break;
      final children = childrenByParent[cursor] ?? const <StudyTask>[];
      if (children.isEmpty) break;
      final derived = children.every((c) => c.status == taskDone)
          ? taskDone
          : children.every((c) => c.status == taskTodo)
          ? taskTodo
          : taskInProgress;
      if (parent.status != derived) {
        final updatedParent = parent.copyWith(status: derived, updatedAt: now);
        await (db.update(db.studyTasks)..where((t) => t.id.equals(cursor!)))
            .write(
              StudyTasksCompanion(
                status: Value(derived),
                updatedAt: Value(now),
              ),
            );
        byId[cursor] = updatedParent;
        final siblings = childrenByParent[parent.parentId];
        if (siblings != null) {
          final index = siblings.indexWhere((t) => t.id == cursor);
          if (index >= 0) siblings[index] = updatedParent;
        }
      }
      cursor = parent.parentId;
    }
  }

  Future<void> _touchBoard(String boardId, DateTime now) => (db.update(
    db.taskBoards,
  )..where((b) => b.id.equals(boardId))).write(TaskBoardsCompanion(updatedAt: Value(now)));
}
