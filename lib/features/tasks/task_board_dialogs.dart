part of "task_boards_screen.dart";

extension _TaskBoardDialogs on _TaskBoardsScreenState {
  Future<void> _deleteBoard(TaskBoard board) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.taskBoardDelete),
        content: Text(ctx.l10n.taskBoardDeleteConfirm(board.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.l10n.delete),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await act(
        context,
        () => ref.read(appControllerProvider).tasks.deleteBoard(board.id),
      );
    }
  }

  Future<void> _editBoard([TaskBoard? board]) async {
    final title = TextEditingController(text: board?.title ?? "");
    final subject = TextEditingController(text: board?.subject ?? "");
    final notes = TextEditingController(text: board?.notes ?? "");
    String? error;
    try {
      final savedId = await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(
              board == null ? ctx.l10n.taskBoardAdd : ctx.l10n.taskBoardEdit,
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      key: const Key("task-board-title"),
                      controller: title,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.taskBoardTitle,
                        hintText: ctx.l10n.taskBoardTitleHint,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key("task-board-subject"),
                      controller: subject,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.taskBoardSubject,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key("task-board-notes"),
                      controller: notes,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.taskBoardNotes,
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(ctx.l10n.cancel),
              ),
              FilledButton(
                key: const Key("task-board-save"),
                onPressed: () async {
                  if (title.text.trim().isEmpty) {
                    setDialogState(
                      () => error = ctx.l10n.taskBoardTitleRequired,
                    );
                    return;
                  }
                  String? id;
                  await act(ctx, () async {
                    id = await ref
                        .read(appControllerProvider)
                        .tasks
                        .saveBoard(
                          id: board?.id,
                          title: title.text,
                          subject: subject.text,
                          notes: notes.text,
                        );
                  });
                  if (id != null && ctx.mounted) Navigator.pop(ctx, id);
                },
                child: Text(ctx.l10n.save),
              ),
            ],
          ),
        ),
      );
      if (savedId != null) {
        _selectBoard(savedId);
      }
    } finally {
      title.dispose();
      subject.dispose();
      notes.dispose();
    }
  }

  Future<void> _deleteTask(StudyTask task) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.taskDelete),
        content: Text(ctx.l10n.taskDeleteConfirm(task.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.l10n.delete),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await act(
        context,
        () => ref.read(appControllerProvider).tasks.deleteTask(task.id),
      );
    }
  }

  Future<void> _editTask({
    required String boardId,
    String? parentId,
    StudyTask? task,
  }) async {
    final title = TextEditingController(text: task?.title ?? "");
    final notes = TextEditingController(text: task?.notes ?? "");
    var status = task?.status ?? taskTodo;
    String? error;
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(
              task == null
                  ? (parentId == null
                        ? ctx.l10n.taskAddRoot
                        : ctx.l10n.taskAddChild)
                  : ctx.l10n.taskEdit,
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      key: const Key("task-title-input"),
                      controller: title,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.taskTitle,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key("task-notes-input"),
                      controller: notes,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.taskNotes,
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppSelectField<String>(
                      key: const Key("task-status-select"),
                      initialValue: status,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.taskStatusLabel,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: taskTodo,
                          child: Text(ctx.l10n.taskStatusTodo),
                        ),
                        DropdownMenuItem(
                          value: taskInProgress,
                          child: Text(ctx.l10n.taskStatusInProgress),
                        ),
                        DropdownMenuItem(
                          value: taskDone,
                          child: Text(ctx.l10n.taskStatusDone),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => status = value);
                        }
                      },
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(ctx.l10n.cancel),
              ),
              FilledButton(
                key: const Key("task-save"),
                onPressed: () async {
                  if (title.text.trim().isEmpty) {
                    setDialogState(() => error = ctx.l10n.taskTitleRequired);
                    return;
                  }
                  var saved = false;
                  await act(ctx, () async {
                    final tasks = ref.read(appControllerProvider).tasks;
                    if (task == null) {
                      await tasks.createTask(
                        boardId: boardId,
                        parentId: parentId,
                        title: title.text,
                        notes: notes.text,
                        status: status,
                      );
                    } else {
                      await tasks.updateTask(
                        id: task.id,
                        title: title.text,
                        notes: notes.text,
                        status: status,
                      );
                    }
                    saved = true;
                  });
                  if (saved && ctx.mounted) Navigator.pop(ctx);
                },
                child: Text(ctx.l10n.save),
              ),
            ],
          ),
        ),
      );
    } finally {
      title.dispose();
      notes.dispose();
    }
  }
}
