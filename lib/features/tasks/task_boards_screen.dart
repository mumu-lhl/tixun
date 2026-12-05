import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:go_router/go_router.dart";
import "package:material_ui/material_ui.dart";

import "../../app/controller.dart";
import "../../core/database/database.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/ui/actions.dart";
import "../../core/ui/app_menu.dart";
import "../../core/ui/cached_stream_builder.dart";
import "task_store.dart";

part "task_board_dialogs.dart";

class TaskBoardsScreen extends ConsumerStatefulWidget {
  const TaskBoardsScreen({super.key});

  @override
  ConsumerState<TaskBoardsScreen> createState() => _TaskBoardsScreenState();
}

class _TaskBoardsScreenState extends ConsumerState<TaskBoardsScreen> {
  late final Stream<List<TaskBoard>> _boardsStream;
  String? _selectedBoardId;
  Stream<List<StudyTask>>? _tasksStream;
  String? _tasksStreamBoardId;
  final Set<String> _collapsed = {};

  @override
  void initState() {
    super.initState();
    _boardsStream = ref.read(appControllerProvider).tasks.watchBoards();
  }

  void _ensureTasksStream(String boardId) {
    if (_tasksStreamBoardId == boardId && _tasksStream != null) return;
    _tasksStreamBoardId = boardId;
    _tasksStream = ref.read(appControllerProvider).tasks.watchTasks(boardId);
  }

  String _nextStatus(String current) => switch (current) {
    taskTodo => taskInProgress,
    taskInProgress => taskDone,
    _ => taskTodo,
  };

  ({IconData icon, Color color, String label}) _statusVisual(
    BuildContext context,
    String status,
    ColorScheme colors,
  ) => switch (status) {
    taskDone => (
      icon: Icons.check_circle,
      color: colors.brightness == Brightness.dark
          ? const Color(0xFF81C784)
          : const Color(0xFF2E7D32),
      label: context.l10n.taskStatusDone,
    ),
    taskInProgress => (
      icon: Icons.timelapse,
      color: colors.primary,
      label: context.l10n.taskStatusInProgress,
    ),
    _ => (
      icon: Icons.radio_button_unchecked,
      color: colors.onSurfaceVariant,
      label: context.l10n.taskStatusTodo,
    ),
  };

  Future<void> _openAiChat(
    AppController c, {
    required String prompt,
  }) async {
    await c.prepareSubjectChat();
    if (!mounted) return;
    unawaited(context.push("/chat", extra: prompt));
  }

  void _selectBoard(String id) {
    if (mounted) setState(() => _selectedBoardId = id);
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(appControllerProvider);
    final store = c.tasks;
    final colors = Theme.of(context).colorScheme;
    return CachedStreamBuilder<List<TaskBoard>>(
      owner: store,
      cacheKey: "task_boards",
      stream: _boardsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(context.l10n.taskBoardsLoadError));
        }
        if (!snapshot.hasData) return const SizedBox.expand();
        final boards = snapshot.data!;
        final selectedBoard = boards.isEmpty
            ? null
            : boards.where((b) => b.id == _selectedBoardId).firstOrNull ??
                  boards.first;
        if (selectedBoard != null) {
          _ensureTasksStream(selectedBoard.id);
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 20, 8),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 850),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          BackButton(
                            onPressed: () => context.canPop()
                                ? context.pop()
                                : context.go("/study"),
                          ),
                          Expanded(
                            child: Text(
                              context.l10n.tasksTitle,
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                          ),
                          if (selectedBoard != null) ...[
                            IconButton(
                              key: const Key("task-board-ai"),
                              tooltip: context.l10n.taskBoardAiOrganize,
                              onPressed: () => act(
                                context,
                                () => _openAiChat(
                                  c,
                                  prompt: context.l10n.taskAiOrganizePrompt(
                                    selectedBoard.title,
                                    selectedBoard.id,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.auto_awesome_outlined),
                            ),
                            PopupMenuButton<String>(
                              key: const Key("task-board-menu"),
                              onSelected: (action) {
                                if (action == "edit") {
                                  unawaited(_editBoard(selectedBoard));
                                } else if (action == "delete") {
                                  unawaited(_deleteBoard(selectedBoard));
                                }
                              },
                              itemBuilder: (ctx) => [
                                PopupMenuItem(
                                  value: "edit",
                                  child: Text(ctx.l10n.taskBoardEdit),
                                ),
                                PopupMenuItem(
                                  value: "delete",
                                  child: Text(ctx.l10n.taskBoardDelete),
                                ),
                              ],
                            ),
                          ],
                          IconButton.filledTonal(
                            key: const Key("task-board-add"),
                            tooltip: context.l10n.taskBoardAdd,
                            onPressed: () => _editBoard(),
                            icon: const Icon(Icons.add),
                          ),
                        ],
                      ),
                      if (boards.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final board in boards)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    key: Key("task-board-chip-${board.id}"),
                                    label: Text(board.title),
                                    selected: board.id == selectedBoard?.id,
                                    onSelected: (_) => setState(
                                      () => _selectedBoardId = board.id,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: selectedBoard == null
                  ? _emptyBoards(context, colors)
                  : _boardContent(context, c, selectedBoard, colors),
            ),
          ],
        );
      },
    );
  }

  Widget _emptyBoards(BuildContext context, ColorScheme colors) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.checklist_outlined,
              size: 48,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              context.l10n.taskBoardsEmpty,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key("task-board-empty-add"),
              onPressed: () => _editBoard(),
              icon: const Icon(Icons.add),
              label: Text(context.l10n.taskBoardAdd),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _boardContent(
    BuildContext context,
    AppController c,
    TaskBoard board,
    ColorScheme colors,
  ) {
    return CachedStreamBuilder<List<StudyTask>>(
      owner: c.tasks,
      cacheKey: "tasks:${board.id}",
      stream: _tasksStream!,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(context.l10n.taskBoardsLoadError));
        }
        if (!snapshot.hasData) return const SizedBox.expand();
        final all = snapshot.data!;
        final childrenByParent = <String?, List<StudyTask>>{};
        for (final t in all) {
          childrenByParent.putIfAbsent(t.parentId, () => []).add(t);
        }
        final rows = <({StudyTask task, int depth, List<StudyTask> children})>[];
        void visit(String? parentId, int depth) {
          for (final task in childrenByParent[parentId] ?? const <StudyTask>[]) {
            final children = childrenByParent[task.id] ?? const <StudyTask>[];
            rows.add((task: task, depth: depth, children: children));
            if (children.isNotEmpty && !_collapsed.contains(task.id)) {
              visit(task.id, depth + 1);
            }
          }
        }

        visit(null, 0);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 850),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (board.subject.isNotEmpty || board.notes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          [
                            if (board.subject.isNotEmpty) board.subject,
                            if (board.notes.isNotEmpty) board.notes,
                          ].join(" · "),
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (rows.isEmpty)
                      Card.outlined(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            context.l10n.tasksEmptyInBoard,
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                      )
                    else
                      for (final row in rows)
                        _taskTile(context, c, board, row, colors),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        key: const Key("task-add-root"),
                        onPressed: () => _editTask(boardId: board.id),
                        icon: const Icon(Icons.add),
                        label: Text(context.l10n.taskAddRoot),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _taskTile(
    BuildContext context,
    AppController c,
    TaskBoard board,
    ({StudyTask task, int depth, List<StudyTask> children}) row,
    ColorScheme colors,
  ) {
    final task = row.task;
    final visual = _statusVisual(context, task.status, colors);
    final hasChildren = row.children.isNotEmpty;
    final doneChildren = row.children
        .where((child) => child.status == taskDone)
        .length;
    final isCollapsed = _collapsed.contains(task.id);
    return Card.outlined(
      margin: EdgeInsets.fromLTRB((row.depth * 20).toDouble(), 0, 0, 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          children: [
            if (hasChildren)
              IconButton(
                key: Key("task-expand-${task.id}"),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  if (isCollapsed) {
                    _collapsed.remove(task.id);
                  } else {
                    _collapsed.add(task.id);
                  }
                }),
                icon: Icon(
                  isCollapsed ? Icons.chevron_right : Icons.expand_more,
                  size: 20,
                ),
              )
            else
              const SizedBox(width: 12),
            IconButton(
              key: Key("task-status-${task.id}"),
              tooltip: visual.label,
              onPressed: () => act(
                context,
                () => c.tasks.setTaskStatus(task.id, _nextStatus(task.status)),
              ),
              icon: Icon(visual.icon, color: visual.color),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _editTask(boardId: board.id, task: task),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              task.title,
                              style: TextStyle(
                                fontWeight: hasChildren
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: task.status == taskDone
                                    ? colors.onSurfaceVariant
                                    : colors.onSurface,
                              ),
                            ),
                          ),
                          if (hasChildren)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Text(
                                "$doneChildren/${row.children.length}",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (task.notes.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            task.notes,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              key: Key("task-add-child-${task.id}"),
              tooltip: context.l10n.taskAddChild,
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  _editTask(boardId: board.id, parentId: task.id),
              icon: const Icon(Icons.subdirectory_arrow_right, size: 18),
            ),
            IconButton(
              key: Key("task-ask-ai-${task.id}"),
              tooltip: context.l10n.taskAskAi,
              visualDensity: VisualDensity.compact,
              onPressed: () => act(
                context,
                () => _openAiChat(
                  c,
                  prompt: context.l10n.taskAiFocusPrompt(
                    board.title,
                    task.title,
                    task.id,
                  ),
                ),
              ),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            ),
            PopupMenuButton<String>(
              key: Key("task-menu-${task.id}"),
              onSelected: (value) {
                if (value == "edit") {
                  unawaited(_editTask(boardId: board.id, task: task));
                } else if (value == "delete") {
                  unawaited(_deleteTask(task));
                } else if (taskStatuses.contains(value)) {
                  unawaited(
                    act(context, () => c.tasks.setTaskStatus(task.id, value)),
                  );
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: taskTodo,
                  child: Text(ctx.l10n.taskStatusTodo),
                ),
                PopupMenuItem(
                  value: taskInProgress,
                  child: Text(ctx.l10n.taskStatusInProgress),
                ),
                PopupMenuItem(
                  value: taskDone,
                  child: Text(ctx.l10n.taskStatusDone),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(value: "edit", child: Text(ctx.l10n.taskEdit)),
                PopupMenuItem(
                  value: "delete",
                  child: Text(ctx.l10n.taskDelete),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
