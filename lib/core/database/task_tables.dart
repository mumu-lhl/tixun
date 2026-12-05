part of "database.dart";

class TaskBoards extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get subject => text().withDefault(const Constant(""))();
  TextColumn get notes => text().withDefault(const Constant(""))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {id};
}

class StudyTasks extends Table {
  TextColumn get id => text()();
  TextColumn get boardId =>
      text().references(TaskBoards, #id, onDelete: KeyAction.cascade)();
  TextColumn get parentId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get notes => text().withDefault(const Constant(""))();
  TextColumn get status => text().withDefault(const Constant("todo"))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {id};
}
