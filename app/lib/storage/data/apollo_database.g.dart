// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'apollo_database.dart';

// ignore_for_file: type=lint
class $ConversationsTableTable extends ConversationsTable
    with TableInfo<$ConversationsTableTable, ConversationRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ConversationsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _emojiMeta = const VerificationMeta('emoji');
  @override
  late final GeneratedColumn<String> emoji = GeneratedColumn<String>(
    'emoji',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _latestMessageIdMeta = const VerificationMeta(
    'latestMessageId',
  );
  @override
  late final GeneratedColumn<int> latestMessageId = GeneratedColumn<int>(
    'latest_message_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastReadMessageIdMeta = const VerificationMeta(
    'lastReadMessageId',
  );
  @override
  late final GeneratedColumn<int> lastReadMessageId = GeneratedColumn<int>(
    'last_read_message_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _remoteReadMessageIdMeta =
      const VerificationMeta('remoteReadMessageId');
  @override
  late final GeneratedColumn<int> remoteReadMessageId = GeneratedColumn<int>(
    'remote_read_message_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _latestMessagePreviewMeta =
      const VerificationMeta('latestMessagePreview');
  @override
  late final GeneratedColumn<String> latestMessagePreview =
      GeneratedColumn<String>(
        'latest_message_preview',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    emoji,
    latestMessageId,
    lastReadMessageId,
    remoteReadMessageId,
    latestMessagePreview,
    createdAtMs,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'conversations';
  @override
  VerificationContext validateIntegrity(
    Insertable<ConversationRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('emoji')) {
      context.handle(
        _emojiMeta,
        emoji.isAcceptableOrUnknown(data['emoji']!, _emojiMeta),
      );
    }
    if (data.containsKey('latest_message_id')) {
      context.handle(
        _latestMessageIdMeta,
        latestMessageId.isAcceptableOrUnknown(
          data['latest_message_id']!,
          _latestMessageIdMeta,
        ),
      );
    }
    if (data.containsKey('last_read_message_id')) {
      context.handle(
        _lastReadMessageIdMeta,
        lastReadMessageId.isAcceptableOrUnknown(
          data['last_read_message_id']!,
          _lastReadMessageIdMeta,
        ),
      );
    }
    if (data.containsKey('remote_read_message_id')) {
      context.handle(
        _remoteReadMessageIdMeta,
        remoteReadMessageId.isAcceptableOrUnknown(
          data['remote_read_message_id']!,
          _remoteReadMessageIdMeta,
        ),
      );
    }
    if (data.containsKey('latest_message_preview')) {
      context.handle(
        _latestMessagePreviewMeta,
        latestMessagePreview.isAcceptableOrUnknown(
          data['latest_message_preview']!,
          _latestMessagePreviewMeta,
        ),
      );
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtMsMeta);
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ConversationRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ConversationRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      ),
      emoji: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}emoji'],
      ),
      latestMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}latest_message_id'],
      ),
      lastReadMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_read_message_id'],
      ),
      remoteReadMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}remote_read_message_id'],
      ),
      latestMessagePreview: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}latest_message_preview'],
      ),
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $ConversationsTableTable createAlias(String alias) {
    return $ConversationsTableTable(attachedDatabase, alias);
  }
}

class ConversationRow extends DataClass implements Insertable<ConversationRow> {
  final String id;
  final String? title;
  final String? emoji;
  final int? latestMessageId;
  final int? lastReadMessageId;
  final int? remoteReadMessageId;
  final String? latestMessagePreview;
  final int createdAtMs;
  final int updatedAtMs;
  const ConversationRow({
    required this.id,
    this.title,
    this.emoji,
    this.latestMessageId,
    this.lastReadMessageId,
    this.remoteReadMessageId,
    this.latestMessagePreview,
    required this.createdAtMs,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    if (!nullToAbsent || emoji != null) {
      map['emoji'] = Variable<String>(emoji);
    }
    if (!nullToAbsent || latestMessageId != null) {
      map['latest_message_id'] = Variable<int>(latestMessageId);
    }
    if (!nullToAbsent || lastReadMessageId != null) {
      map['last_read_message_id'] = Variable<int>(lastReadMessageId);
    }
    if (!nullToAbsent || remoteReadMessageId != null) {
      map['remote_read_message_id'] = Variable<int>(remoteReadMessageId);
    }
    if (!nullToAbsent || latestMessagePreview != null) {
      map['latest_message_preview'] = Variable<String>(latestMessagePreview);
    }
    map['created_at_ms'] = Variable<int>(createdAtMs);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  ConversationsTableCompanion toCompanion(bool nullToAbsent) {
    return ConversationsTableCompanion(
      id: Value(id),
      title: title == null && nullToAbsent
          ? const Value.absent()
          : Value(title),
      emoji: emoji == null && nullToAbsent
          ? const Value.absent()
          : Value(emoji),
      latestMessageId: latestMessageId == null && nullToAbsent
          ? const Value.absent()
          : Value(latestMessageId),
      lastReadMessageId: lastReadMessageId == null && nullToAbsent
          ? const Value.absent()
          : Value(lastReadMessageId),
      remoteReadMessageId: remoteReadMessageId == null && nullToAbsent
          ? const Value.absent()
          : Value(remoteReadMessageId),
      latestMessagePreview: latestMessagePreview == null && nullToAbsent
          ? const Value.absent()
          : Value(latestMessagePreview),
      createdAtMs: Value(createdAtMs),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory ConversationRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ConversationRow(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String?>(json['title']),
      emoji: serializer.fromJson<String?>(json['emoji']),
      latestMessageId: serializer.fromJson<int?>(json['latestMessageId']),
      lastReadMessageId: serializer.fromJson<int?>(json['lastReadMessageId']),
      remoteReadMessageId: serializer.fromJson<int?>(
        json['remoteReadMessageId'],
      ),
      latestMessagePreview: serializer.fromJson<String?>(
        json['latestMessagePreview'],
      ),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String?>(title),
      'emoji': serializer.toJson<String?>(emoji),
      'latestMessageId': serializer.toJson<int?>(latestMessageId),
      'lastReadMessageId': serializer.toJson<int?>(lastReadMessageId),
      'remoteReadMessageId': serializer.toJson<int?>(remoteReadMessageId),
      'latestMessagePreview': serializer.toJson<String?>(latestMessagePreview),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  ConversationRow copyWith({
    String? id,
    Value<String?> title = const Value.absent(),
    Value<String?> emoji = const Value.absent(),
    Value<int?> latestMessageId = const Value.absent(),
    Value<int?> lastReadMessageId = const Value.absent(),
    Value<int?> remoteReadMessageId = const Value.absent(),
    Value<String?> latestMessagePreview = const Value.absent(),
    int? createdAtMs,
    int? updatedAtMs,
  }) => ConversationRow(
    id: id ?? this.id,
    title: title.present ? title.value : this.title,
    emoji: emoji.present ? emoji.value : this.emoji,
    latestMessageId: latestMessageId.present
        ? latestMessageId.value
        : this.latestMessageId,
    lastReadMessageId: lastReadMessageId.present
        ? lastReadMessageId.value
        : this.lastReadMessageId,
    remoteReadMessageId: remoteReadMessageId.present
        ? remoteReadMessageId.value
        : this.remoteReadMessageId,
    latestMessagePreview: latestMessagePreview.present
        ? latestMessagePreview.value
        : this.latestMessagePreview,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  ConversationRow copyWithCompanion(ConversationsTableCompanion data) {
    return ConversationRow(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      emoji: data.emoji.present ? data.emoji.value : this.emoji,
      latestMessageId: data.latestMessageId.present
          ? data.latestMessageId.value
          : this.latestMessageId,
      lastReadMessageId: data.lastReadMessageId.present
          ? data.lastReadMessageId.value
          : this.lastReadMessageId,
      remoteReadMessageId: data.remoteReadMessageId.present
          ? data.remoteReadMessageId.value
          : this.remoteReadMessageId,
      latestMessagePreview: data.latestMessagePreview.present
          ? data.latestMessagePreview.value
          : this.latestMessagePreview,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ConversationRow(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('emoji: $emoji, ')
          ..write('latestMessageId: $latestMessageId, ')
          ..write('lastReadMessageId: $lastReadMessageId, ')
          ..write('remoteReadMessageId: $remoteReadMessageId, ')
          ..write('latestMessagePreview: $latestMessagePreview, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    emoji,
    latestMessageId,
    lastReadMessageId,
    remoteReadMessageId,
    latestMessagePreview,
    createdAtMs,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ConversationRow &&
          other.id == this.id &&
          other.title == this.title &&
          other.emoji == this.emoji &&
          other.latestMessageId == this.latestMessageId &&
          other.lastReadMessageId == this.lastReadMessageId &&
          other.remoteReadMessageId == this.remoteReadMessageId &&
          other.latestMessagePreview == this.latestMessagePreview &&
          other.createdAtMs == this.createdAtMs &&
          other.updatedAtMs == this.updatedAtMs);
}

class ConversationsTableCompanion extends UpdateCompanion<ConversationRow> {
  final Value<String> id;
  final Value<String?> title;
  final Value<String?> emoji;
  final Value<int?> latestMessageId;
  final Value<int?> lastReadMessageId;
  final Value<int?> remoteReadMessageId;
  final Value<String?> latestMessagePreview;
  final Value<int> createdAtMs;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const ConversationsTableCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.emoji = const Value.absent(),
    this.latestMessageId = const Value.absent(),
    this.lastReadMessageId = const Value.absent(),
    this.remoteReadMessageId = const Value.absent(),
    this.latestMessagePreview = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ConversationsTableCompanion.insert({
    required String id,
    this.title = const Value.absent(),
    this.emoji = const Value.absent(),
    this.latestMessageId = const Value.absent(),
    this.lastReadMessageId = const Value.absent(),
    this.remoteReadMessageId = const Value.absent(),
    this.latestMessagePreview = const Value.absent(),
    required int createdAtMs,
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       createdAtMs = Value(createdAtMs),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<ConversationRow> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? emoji,
    Expression<int>? latestMessageId,
    Expression<int>? lastReadMessageId,
    Expression<int>? remoteReadMessageId,
    Expression<String>? latestMessagePreview,
    Expression<int>? createdAtMs,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (emoji != null) 'emoji': emoji,
      if (latestMessageId != null) 'latest_message_id': latestMessageId,
      if (lastReadMessageId != null) 'last_read_message_id': lastReadMessageId,
      if (remoteReadMessageId != null)
        'remote_read_message_id': remoteReadMessageId,
      if (latestMessagePreview != null)
        'latest_message_preview': latestMessagePreview,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ConversationsTableCompanion copyWith({
    Value<String>? id,
    Value<String?>? title,
    Value<String?>? emoji,
    Value<int?>? latestMessageId,
    Value<int?>? lastReadMessageId,
    Value<int?>? remoteReadMessageId,
    Value<String?>? latestMessagePreview,
    Value<int>? createdAtMs,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return ConversationsTableCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      emoji: emoji ?? this.emoji,
      latestMessageId: latestMessageId ?? this.latestMessageId,
      lastReadMessageId: lastReadMessageId ?? this.lastReadMessageId,
      remoteReadMessageId: remoteReadMessageId ?? this.remoteReadMessageId,
      latestMessagePreview: latestMessagePreview ?? this.latestMessagePreview,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (emoji.present) {
      map['emoji'] = Variable<String>(emoji.value);
    }
    if (latestMessageId.present) {
      map['latest_message_id'] = Variable<int>(latestMessageId.value);
    }
    if (lastReadMessageId.present) {
      map['last_read_message_id'] = Variable<int>(lastReadMessageId.value);
    }
    if (remoteReadMessageId.present) {
      map['remote_read_message_id'] = Variable<int>(remoteReadMessageId.value);
    }
    if (latestMessagePreview.present) {
      map['latest_message_preview'] = Variable<String>(
        latestMessagePreview.value,
      );
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ConversationsTableCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('emoji: $emoji, ')
          ..write('latestMessageId: $latestMessageId, ')
          ..write('lastReadMessageId: $lastReadMessageId, ')
          ..write('remoteReadMessageId: $remoteReadMessageId, ')
          ..write('latestMessagePreview: $latestMessagePreview, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MessagesTableTable extends MessagesTable
    with TableInfo<$MessagesTableTable, MessageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessagesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _localIdMeta = const VerificationMeta(
    'localId',
  );
  @override
  late final GeneratedColumn<int> localId = GeneratedColumn<int>(
    'local_id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES conversations (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _serverMessageIdMeta = const VerificationMeta(
    'serverMessageId',
  );
  @override
  late final GeneratedColumn<int> serverMessageId = GeneratedColumn<int>(
    'server_message_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _clientMessageIdMeta = const VerificationMeta(
    'clientMessageId',
  );
  @override
  late final GeneratedColumn<String> clientMessageId = GeneratedColumn<String>(
    'client_message_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
    'role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contentMeta = const VerificationMeta(
    'content',
  );
  @override
  late final GeneratedColumn<String> content = GeneratedColumn<String>(
    'content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _attachmentsJsonMeta = const VerificationMeta(
    'attachmentsJson',
  );
  @override
  late final GeneratedColumn<String> attachmentsJson = GeneratedColumn<String>(
    'attachments_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _spokenLinesJsonMeta = const VerificationMeta(
    'spokenLinesJson',
  );
  @override
  late final GeneratedColumn<String> spokenLinesJson = GeneratedColumn<String>(
    'spoken_lines_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    localId,
    conversationId,
    serverMessageId,
    clientMessageId,
    role,
    content,
    attachmentsJson,
    spokenLinesJson,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<MessageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('local_id')) {
      context.handle(
        _localIdMeta,
        localId.isAcceptableOrUnknown(data['local_id']!, _localIdMeta),
      );
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('server_message_id')) {
      context.handle(
        _serverMessageIdMeta,
        serverMessageId.isAcceptableOrUnknown(
          data['server_message_id']!,
          _serverMessageIdMeta,
        ),
      );
    }
    if (data.containsKey('client_message_id')) {
      context.handle(
        _clientMessageIdMeta,
        clientMessageId.isAcceptableOrUnknown(
          data['client_message_id']!,
          _clientMessageIdMeta,
        ),
      );
    }
    if (data.containsKey('role')) {
      context.handle(
        _roleMeta,
        role.isAcceptableOrUnknown(data['role']!, _roleMeta),
      );
    } else if (isInserting) {
      context.missing(_roleMeta);
    }
    if (data.containsKey('content')) {
      context.handle(
        _contentMeta,
        content.isAcceptableOrUnknown(data['content']!, _contentMeta),
      );
    } else if (isInserting) {
      context.missing(_contentMeta);
    }
    if (data.containsKey('attachments_json')) {
      context.handle(
        _attachmentsJsonMeta,
        attachmentsJson.isAcceptableOrUnknown(
          data['attachments_json']!,
          _attachmentsJsonMeta,
        ),
      );
    }
    if (data.containsKey('spoken_lines_json')) {
      context.handle(
        _spokenLinesJsonMeta,
        spokenLinesJson.isAcceptableOrUnknown(
          data['spoken_lines_json']!,
          _spokenLinesJsonMeta,
        ),
      );
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {localId};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {conversationId, serverMessageId},
    {clientMessageId},
  ];
  @override
  MessageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MessageRow(
      localId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}local_id'],
      )!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      serverMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}server_message_id'],
      ),
      clientMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_message_id'],
      ),
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
      attachmentsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}attachments_json'],
      ),
      spokenLinesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}spoken_lines_json'],
      ),
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $MessagesTableTable createAlias(String alias) {
    return $MessagesTableTable(attachedDatabase, alias);
  }
}

class MessageRow extends DataClass implements Insertable<MessageRow> {
  final int localId;
  final String conversationId;
  final int? serverMessageId;
  final String? clientMessageId;
  final String role;
  final String content;
  final String? attachmentsJson;
  final String? spokenLinesJson;
  final int createdAtMs;
  const MessageRow({
    required this.localId,
    required this.conversationId,
    this.serverMessageId,
    this.clientMessageId,
    required this.role,
    required this.content,
    this.attachmentsJson,
    this.spokenLinesJson,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['local_id'] = Variable<int>(localId);
    map['conversation_id'] = Variable<String>(conversationId);
    if (!nullToAbsent || serverMessageId != null) {
      map['server_message_id'] = Variable<int>(serverMessageId);
    }
    if (!nullToAbsent || clientMessageId != null) {
      map['client_message_id'] = Variable<String>(clientMessageId);
    }
    map['role'] = Variable<String>(role);
    map['content'] = Variable<String>(content);
    if (!nullToAbsent || attachmentsJson != null) {
      map['attachments_json'] = Variable<String>(attachmentsJson);
    }
    if (!nullToAbsent || spokenLinesJson != null) {
      map['spoken_lines_json'] = Variable<String>(spokenLinesJson);
    }
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  MessagesTableCompanion toCompanion(bool nullToAbsent) {
    return MessagesTableCompanion(
      localId: Value(localId),
      conversationId: Value(conversationId),
      serverMessageId: serverMessageId == null && nullToAbsent
          ? const Value.absent()
          : Value(serverMessageId),
      clientMessageId: clientMessageId == null && nullToAbsent
          ? const Value.absent()
          : Value(clientMessageId),
      role: Value(role),
      content: Value(content),
      attachmentsJson: attachmentsJson == null && nullToAbsent
          ? const Value.absent()
          : Value(attachmentsJson),
      spokenLinesJson: spokenLinesJson == null && nullToAbsent
          ? const Value.absent()
          : Value(spokenLinesJson),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory MessageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MessageRow(
      localId: serializer.fromJson<int>(json['localId']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      serverMessageId: serializer.fromJson<int?>(json['serverMessageId']),
      clientMessageId: serializer.fromJson<String?>(json['clientMessageId']),
      role: serializer.fromJson<String>(json['role']),
      content: serializer.fromJson<String>(json['content']),
      attachmentsJson: serializer.fromJson<String?>(json['attachmentsJson']),
      spokenLinesJson: serializer.fromJson<String?>(json['spokenLinesJson']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'localId': serializer.toJson<int>(localId),
      'conversationId': serializer.toJson<String>(conversationId),
      'serverMessageId': serializer.toJson<int?>(serverMessageId),
      'clientMessageId': serializer.toJson<String?>(clientMessageId),
      'role': serializer.toJson<String>(role),
      'content': serializer.toJson<String>(content),
      'attachmentsJson': serializer.toJson<String?>(attachmentsJson),
      'spokenLinesJson': serializer.toJson<String?>(spokenLinesJson),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  MessageRow copyWith({
    int? localId,
    String? conversationId,
    Value<int?> serverMessageId = const Value.absent(),
    Value<String?> clientMessageId = const Value.absent(),
    String? role,
    String? content,
    Value<String?> attachmentsJson = const Value.absent(),
    Value<String?> spokenLinesJson = const Value.absent(),
    int? createdAtMs,
  }) => MessageRow(
    localId: localId ?? this.localId,
    conversationId: conversationId ?? this.conversationId,
    serverMessageId: serverMessageId.present
        ? serverMessageId.value
        : this.serverMessageId,
    clientMessageId: clientMessageId.present
        ? clientMessageId.value
        : this.clientMessageId,
    role: role ?? this.role,
    content: content ?? this.content,
    attachmentsJson: attachmentsJson.present
        ? attachmentsJson.value
        : this.attachmentsJson,
    spokenLinesJson: spokenLinesJson.present
        ? spokenLinesJson.value
        : this.spokenLinesJson,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  MessageRow copyWithCompanion(MessagesTableCompanion data) {
    return MessageRow(
      localId: data.localId.present ? data.localId.value : this.localId,
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
      serverMessageId: data.serverMessageId.present
          ? data.serverMessageId.value
          : this.serverMessageId,
      clientMessageId: data.clientMessageId.present
          ? data.clientMessageId.value
          : this.clientMessageId,
      role: data.role.present ? data.role.value : this.role,
      content: data.content.present ? data.content.value : this.content,
      attachmentsJson: data.attachmentsJson.present
          ? data.attachmentsJson.value
          : this.attachmentsJson,
      spokenLinesJson: data.spokenLinesJson.present
          ? data.spokenLinesJson.value
          : this.spokenLinesJson,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MessageRow(')
          ..write('localId: $localId, ')
          ..write('conversationId: $conversationId, ')
          ..write('serverMessageId: $serverMessageId, ')
          ..write('clientMessageId: $clientMessageId, ')
          ..write('role: $role, ')
          ..write('content: $content, ')
          ..write('attachmentsJson: $attachmentsJson, ')
          ..write('spokenLinesJson: $spokenLinesJson, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    localId,
    conversationId,
    serverMessageId,
    clientMessageId,
    role,
    content,
    attachmentsJson,
    spokenLinesJson,
    createdAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MessageRow &&
          other.localId == this.localId &&
          other.conversationId == this.conversationId &&
          other.serverMessageId == this.serverMessageId &&
          other.clientMessageId == this.clientMessageId &&
          other.role == this.role &&
          other.content == this.content &&
          other.attachmentsJson == this.attachmentsJson &&
          other.spokenLinesJson == this.spokenLinesJson &&
          other.createdAtMs == this.createdAtMs);
}

class MessagesTableCompanion extends UpdateCompanion<MessageRow> {
  final Value<int> localId;
  final Value<String> conversationId;
  final Value<int?> serverMessageId;
  final Value<String?> clientMessageId;
  final Value<String> role;
  final Value<String> content;
  final Value<String?> attachmentsJson;
  final Value<String?> spokenLinesJson;
  final Value<int> createdAtMs;
  const MessagesTableCompanion({
    this.localId = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.serverMessageId = const Value.absent(),
    this.clientMessageId = const Value.absent(),
    this.role = const Value.absent(),
    this.content = const Value.absent(),
    this.attachmentsJson = const Value.absent(),
    this.spokenLinesJson = const Value.absent(),
    this.createdAtMs = const Value.absent(),
  });
  MessagesTableCompanion.insert({
    this.localId = const Value.absent(),
    required String conversationId,
    this.serverMessageId = const Value.absent(),
    this.clientMessageId = const Value.absent(),
    required String role,
    required String content,
    this.attachmentsJson = const Value.absent(),
    this.spokenLinesJson = const Value.absent(),
    required int createdAtMs,
  }) : conversationId = Value(conversationId),
       role = Value(role),
       content = Value(content),
       createdAtMs = Value(createdAtMs);
  static Insertable<MessageRow> custom({
    Expression<int>? localId,
    Expression<String>? conversationId,
    Expression<int>? serverMessageId,
    Expression<String>? clientMessageId,
    Expression<String>? role,
    Expression<String>? content,
    Expression<String>? attachmentsJson,
    Expression<String>? spokenLinesJson,
    Expression<int>? createdAtMs,
  }) {
    return RawValuesInsertable({
      if (localId != null) 'local_id': localId,
      if (conversationId != null) 'conversation_id': conversationId,
      if (serverMessageId != null) 'server_message_id': serverMessageId,
      if (clientMessageId != null) 'client_message_id': clientMessageId,
      if (role != null) 'role': role,
      if (content != null) 'content': content,
      if (attachmentsJson != null) 'attachments_json': attachmentsJson,
      if (spokenLinesJson != null) 'spoken_lines_json': spokenLinesJson,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
    });
  }

  MessagesTableCompanion copyWith({
    Value<int>? localId,
    Value<String>? conversationId,
    Value<int?>? serverMessageId,
    Value<String?>? clientMessageId,
    Value<String>? role,
    Value<String>? content,
    Value<String?>? attachmentsJson,
    Value<String?>? spokenLinesJson,
    Value<int>? createdAtMs,
  }) {
    return MessagesTableCompanion(
      localId: localId ?? this.localId,
      conversationId: conversationId ?? this.conversationId,
      serverMessageId: serverMessageId ?? this.serverMessageId,
      clientMessageId: clientMessageId ?? this.clientMessageId,
      role: role ?? this.role,
      content: content ?? this.content,
      attachmentsJson: attachmentsJson ?? this.attachmentsJson,
      spokenLinesJson: spokenLinesJson ?? this.spokenLinesJson,
      createdAtMs: createdAtMs ?? this.createdAtMs,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (localId.present) {
      map['local_id'] = Variable<int>(localId.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (serverMessageId.present) {
      map['server_message_id'] = Variable<int>(serverMessageId.value);
    }
    if (clientMessageId.present) {
      map['client_message_id'] = Variable<String>(clientMessageId.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
    }
    if (attachmentsJson.present) {
      map['attachments_json'] = Variable<String>(attachmentsJson.value);
    }
    if (spokenLinesJson.present) {
      map['spoken_lines_json'] = Variable<String>(spokenLinesJson.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessagesTableCompanion(')
          ..write('localId: $localId, ')
          ..write('conversationId: $conversationId, ')
          ..write('serverMessageId: $serverMessageId, ')
          ..write('clientMessageId: $clientMessageId, ')
          ..write('role: $role, ')
          ..write('content: $content, ')
          ..write('attachmentsJson: $attachmentsJson, ')
          ..write('spokenLinesJson: $spokenLinesJson, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }
}

class $ActivityStepsTableTable extends ActivityStepsTable
    with TableInfo<$ActivityStepsTableTable, ActivityStepRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ActivityStepsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _localIdMeta = const VerificationMeta(
    'localId',
  );
  @override
  late final GeneratedColumn<int> localId = GeneratedColumn<int>(
    'local_id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _messageLocalIdMeta = const VerificationMeta(
    'messageLocalId',
  );
  @override
  late final GeneratedColumn<int> messageLocalId = GeneratedColumn<int>(
    'message_local_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES messages (local_id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _stepOrderMeta = const VerificationMeta(
    'stepOrder',
  );
  @override
  late final GeneratedColumn<int> stepOrder = GeneratedColumn<int>(
    'step_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stepIdMeta = const VerificationMeta('stepId');
  @override
  late final GeneratedColumn<String> stepId = GeneratedColumn<String>(
    'step_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _timestampMsMeta = const VerificationMeta(
    'timestampMs',
  );
  @override
  late final GeneratedColumn<int> timestampMs = GeneratedColumn<int>(
    'timestamp_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _textContentMeta = const VerificationMeta(
    'textContent',
  );
  @override
  late final GeneratedColumn<String> textContent = GeneratedColumn<String>(
    'text_content',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _toolNameMeta = const VerificationMeta(
    'toolName',
  );
  @override
  late final GeneratedColumn<String> toolName = GeneratedColumn<String>(
    'tool_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _argumentsMeta = const VerificationMeta(
    'arguments',
  );
  @override
  late final GeneratedColumn<String> arguments = GeneratedColumn<String>(
    'arguments',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _resultMeta = const VerificationMeta('result');
  @override
  late final GeneratedColumn<String> result = GeneratedColumn<String>(
    'result',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _errorMeta = const VerificationMeta('error');
  @override
  late final GeneratedColumn<String> error = GeneratedColumn<String>(
    'error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    localId,
    messageLocalId,
    stepOrder,
    stepId,
    kind,
    status,
    timestampMs,
    durationMs,
    textContent,
    toolName,
    arguments,
    result,
    error,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'activity_steps';
  @override
  VerificationContext validateIntegrity(
    Insertable<ActivityStepRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('local_id')) {
      context.handle(
        _localIdMeta,
        localId.isAcceptableOrUnknown(data['local_id']!, _localIdMeta),
      );
    }
    if (data.containsKey('message_local_id')) {
      context.handle(
        _messageLocalIdMeta,
        messageLocalId.isAcceptableOrUnknown(
          data['message_local_id']!,
          _messageLocalIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_messageLocalIdMeta);
    }
    if (data.containsKey('step_order')) {
      context.handle(
        _stepOrderMeta,
        stepOrder.isAcceptableOrUnknown(data['step_order']!, _stepOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_stepOrderMeta);
    }
    if (data.containsKey('step_id')) {
      context.handle(
        _stepIdMeta,
        stepId.isAcceptableOrUnknown(data['step_id']!, _stepIdMeta),
      );
    } else if (isInserting) {
      context.missing(_stepIdMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('timestamp_ms')) {
      context.handle(
        _timestampMsMeta,
        timestampMs.isAcceptableOrUnknown(
          data['timestamp_ms']!,
          _timestampMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_timestampMsMeta);
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('text_content')) {
      context.handle(
        _textContentMeta,
        textContent.isAcceptableOrUnknown(
          data['text_content']!,
          _textContentMeta,
        ),
      );
    }
    if (data.containsKey('tool_name')) {
      context.handle(
        _toolNameMeta,
        toolName.isAcceptableOrUnknown(data['tool_name']!, _toolNameMeta),
      );
    }
    if (data.containsKey('arguments')) {
      context.handle(
        _argumentsMeta,
        arguments.isAcceptableOrUnknown(data['arguments']!, _argumentsMeta),
      );
    }
    if (data.containsKey('result')) {
      context.handle(
        _resultMeta,
        result.isAcceptableOrUnknown(data['result']!, _resultMeta),
      );
    }
    if (data.containsKey('error')) {
      context.handle(
        _errorMeta,
        error.isAcceptableOrUnknown(data['error']!, _errorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {localId};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {messageLocalId, stepId},
  ];
  @override
  ActivityStepRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ActivityStepRow(
      localId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}local_id'],
      )!,
      messageLocalId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}message_local_id'],
      )!,
      stepOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}step_order'],
      )!,
      stepId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}step_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      timestampMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}timestamp_ms'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      ),
      textContent: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text_content'],
      ),
      toolName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool_name'],
      ),
      arguments: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}arguments'],
      ),
      result: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}result'],
      ),
      error: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error'],
      ),
    );
  }

  @override
  $ActivityStepsTableTable createAlias(String alias) {
    return $ActivityStepsTableTable(attachedDatabase, alias);
  }
}

class ActivityStepRow extends DataClass implements Insertable<ActivityStepRow> {
  final int localId;
  final int messageLocalId;
  final int stepOrder;
  final String stepId;
  final String kind;
  final String status;
  final int timestampMs;
  final int? durationMs;
  final String? textContent;
  final String? toolName;
  final String? arguments;
  final String? result;
  final String? error;
  const ActivityStepRow({
    required this.localId,
    required this.messageLocalId,
    required this.stepOrder,
    required this.stepId,
    required this.kind,
    required this.status,
    required this.timestampMs,
    this.durationMs,
    this.textContent,
    this.toolName,
    this.arguments,
    this.result,
    this.error,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['local_id'] = Variable<int>(localId);
    map['message_local_id'] = Variable<int>(messageLocalId);
    map['step_order'] = Variable<int>(stepOrder);
    map['step_id'] = Variable<String>(stepId);
    map['kind'] = Variable<String>(kind);
    map['status'] = Variable<String>(status);
    map['timestamp_ms'] = Variable<int>(timestampMs);
    if (!nullToAbsent || durationMs != null) {
      map['duration_ms'] = Variable<int>(durationMs);
    }
    if (!nullToAbsent || textContent != null) {
      map['text_content'] = Variable<String>(textContent);
    }
    if (!nullToAbsent || toolName != null) {
      map['tool_name'] = Variable<String>(toolName);
    }
    if (!nullToAbsent || arguments != null) {
      map['arguments'] = Variable<String>(arguments);
    }
    if (!nullToAbsent || result != null) {
      map['result'] = Variable<String>(result);
    }
    if (!nullToAbsent || error != null) {
      map['error'] = Variable<String>(error);
    }
    return map;
  }

  ActivityStepsTableCompanion toCompanion(bool nullToAbsent) {
    return ActivityStepsTableCompanion(
      localId: Value(localId),
      messageLocalId: Value(messageLocalId),
      stepOrder: Value(stepOrder),
      stepId: Value(stepId),
      kind: Value(kind),
      status: Value(status),
      timestampMs: Value(timestampMs),
      durationMs: durationMs == null && nullToAbsent
          ? const Value.absent()
          : Value(durationMs),
      textContent: textContent == null && nullToAbsent
          ? const Value.absent()
          : Value(textContent),
      toolName: toolName == null && nullToAbsent
          ? const Value.absent()
          : Value(toolName),
      arguments: arguments == null && nullToAbsent
          ? const Value.absent()
          : Value(arguments),
      result: result == null && nullToAbsent
          ? const Value.absent()
          : Value(result),
      error: error == null && nullToAbsent
          ? const Value.absent()
          : Value(error),
    );
  }

  factory ActivityStepRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ActivityStepRow(
      localId: serializer.fromJson<int>(json['localId']),
      messageLocalId: serializer.fromJson<int>(json['messageLocalId']),
      stepOrder: serializer.fromJson<int>(json['stepOrder']),
      stepId: serializer.fromJson<String>(json['stepId']),
      kind: serializer.fromJson<String>(json['kind']),
      status: serializer.fromJson<String>(json['status']),
      timestampMs: serializer.fromJson<int>(json['timestampMs']),
      durationMs: serializer.fromJson<int?>(json['durationMs']),
      textContent: serializer.fromJson<String?>(json['textContent']),
      toolName: serializer.fromJson<String?>(json['toolName']),
      arguments: serializer.fromJson<String?>(json['arguments']),
      result: serializer.fromJson<String?>(json['result']),
      error: serializer.fromJson<String?>(json['error']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'localId': serializer.toJson<int>(localId),
      'messageLocalId': serializer.toJson<int>(messageLocalId),
      'stepOrder': serializer.toJson<int>(stepOrder),
      'stepId': serializer.toJson<String>(stepId),
      'kind': serializer.toJson<String>(kind),
      'status': serializer.toJson<String>(status),
      'timestampMs': serializer.toJson<int>(timestampMs),
      'durationMs': serializer.toJson<int?>(durationMs),
      'textContent': serializer.toJson<String?>(textContent),
      'toolName': serializer.toJson<String?>(toolName),
      'arguments': serializer.toJson<String?>(arguments),
      'result': serializer.toJson<String?>(result),
      'error': serializer.toJson<String?>(error),
    };
  }

  ActivityStepRow copyWith({
    int? localId,
    int? messageLocalId,
    int? stepOrder,
    String? stepId,
    String? kind,
    String? status,
    int? timestampMs,
    Value<int?> durationMs = const Value.absent(),
    Value<String?> textContent = const Value.absent(),
    Value<String?> toolName = const Value.absent(),
    Value<String?> arguments = const Value.absent(),
    Value<String?> result = const Value.absent(),
    Value<String?> error = const Value.absent(),
  }) => ActivityStepRow(
    localId: localId ?? this.localId,
    messageLocalId: messageLocalId ?? this.messageLocalId,
    stepOrder: stepOrder ?? this.stepOrder,
    stepId: stepId ?? this.stepId,
    kind: kind ?? this.kind,
    status: status ?? this.status,
    timestampMs: timestampMs ?? this.timestampMs,
    durationMs: durationMs.present ? durationMs.value : this.durationMs,
    textContent: textContent.present ? textContent.value : this.textContent,
    toolName: toolName.present ? toolName.value : this.toolName,
    arguments: arguments.present ? arguments.value : this.arguments,
    result: result.present ? result.value : this.result,
    error: error.present ? error.value : this.error,
  );
  ActivityStepRow copyWithCompanion(ActivityStepsTableCompanion data) {
    return ActivityStepRow(
      localId: data.localId.present ? data.localId.value : this.localId,
      messageLocalId: data.messageLocalId.present
          ? data.messageLocalId.value
          : this.messageLocalId,
      stepOrder: data.stepOrder.present ? data.stepOrder.value : this.stepOrder,
      stepId: data.stepId.present ? data.stepId.value : this.stepId,
      kind: data.kind.present ? data.kind.value : this.kind,
      status: data.status.present ? data.status.value : this.status,
      timestampMs: data.timestampMs.present
          ? data.timestampMs.value
          : this.timestampMs,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      textContent: data.textContent.present
          ? data.textContent.value
          : this.textContent,
      toolName: data.toolName.present ? data.toolName.value : this.toolName,
      arguments: data.arguments.present ? data.arguments.value : this.arguments,
      result: data.result.present ? data.result.value : this.result,
      error: data.error.present ? data.error.value : this.error,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ActivityStepRow(')
          ..write('localId: $localId, ')
          ..write('messageLocalId: $messageLocalId, ')
          ..write('stepOrder: $stepOrder, ')
          ..write('stepId: $stepId, ')
          ..write('kind: $kind, ')
          ..write('status: $status, ')
          ..write('timestampMs: $timestampMs, ')
          ..write('durationMs: $durationMs, ')
          ..write('textContent: $textContent, ')
          ..write('toolName: $toolName, ')
          ..write('arguments: $arguments, ')
          ..write('result: $result, ')
          ..write('error: $error')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    localId,
    messageLocalId,
    stepOrder,
    stepId,
    kind,
    status,
    timestampMs,
    durationMs,
    textContent,
    toolName,
    arguments,
    result,
    error,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ActivityStepRow &&
          other.localId == this.localId &&
          other.messageLocalId == this.messageLocalId &&
          other.stepOrder == this.stepOrder &&
          other.stepId == this.stepId &&
          other.kind == this.kind &&
          other.status == this.status &&
          other.timestampMs == this.timestampMs &&
          other.durationMs == this.durationMs &&
          other.textContent == this.textContent &&
          other.toolName == this.toolName &&
          other.arguments == this.arguments &&
          other.result == this.result &&
          other.error == this.error);
}

class ActivityStepsTableCompanion extends UpdateCompanion<ActivityStepRow> {
  final Value<int> localId;
  final Value<int> messageLocalId;
  final Value<int> stepOrder;
  final Value<String> stepId;
  final Value<String> kind;
  final Value<String> status;
  final Value<int> timestampMs;
  final Value<int?> durationMs;
  final Value<String?> textContent;
  final Value<String?> toolName;
  final Value<String?> arguments;
  final Value<String?> result;
  final Value<String?> error;
  const ActivityStepsTableCompanion({
    this.localId = const Value.absent(),
    this.messageLocalId = const Value.absent(),
    this.stepOrder = const Value.absent(),
    this.stepId = const Value.absent(),
    this.kind = const Value.absent(),
    this.status = const Value.absent(),
    this.timestampMs = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.textContent = const Value.absent(),
    this.toolName = const Value.absent(),
    this.arguments = const Value.absent(),
    this.result = const Value.absent(),
    this.error = const Value.absent(),
  });
  ActivityStepsTableCompanion.insert({
    this.localId = const Value.absent(),
    required int messageLocalId,
    required int stepOrder,
    required String stepId,
    required String kind,
    required String status,
    required int timestampMs,
    this.durationMs = const Value.absent(),
    this.textContent = const Value.absent(),
    this.toolName = const Value.absent(),
    this.arguments = const Value.absent(),
    this.result = const Value.absent(),
    this.error = const Value.absent(),
  }) : messageLocalId = Value(messageLocalId),
       stepOrder = Value(stepOrder),
       stepId = Value(stepId),
       kind = Value(kind),
       status = Value(status),
       timestampMs = Value(timestampMs);
  static Insertable<ActivityStepRow> custom({
    Expression<int>? localId,
    Expression<int>? messageLocalId,
    Expression<int>? stepOrder,
    Expression<String>? stepId,
    Expression<String>? kind,
    Expression<String>? status,
    Expression<int>? timestampMs,
    Expression<int>? durationMs,
    Expression<String>? textContent,
    Expression<String>? toolName,
    Expression<String>? arguments,
    Expression<String>? result,
    Expression<String>? error,
  }) {
    return RawValuesInsertable({
      if (localId != null) 'local_id': localId,
      if (messageLocalId != null) 'message_local_id': messageLocalId,
      if (stepOrder != null) 'step_order': stepOrder,
      if (stepId != null) 'step_id': stepId,
      if (kind != null) 'kind': kind,
      if (status != null) 'status': status,
      if (timestampMs != null) 'timestamp_ms': timestampMs,
      if (durationMs != null) 'duration_ms': durationMs,
      if (textContent != null) 'text_content': textContent,
      if (toolName != null) 'tool_name': toolName,
      if (arguments != null) 'arguments': arguments,
      if (result != null) 'result': result,
      if (error != null) 'error': error,
    });
  }

  ActivityStepsTableCompanion copyWith({
    Value<int>? localId,
    Value<int>? messageLocalId,
    Value<int>? stepOrder,
    Value<String>? stepId,
    Value<String>? kind,
    Value<String>? status,
    Value<int>? timestampMs,
    Value<int?>? durationMs,
    Value<String?>? textContent,
    Value<String?>? toolName,
    Value<String?>? arguments,
    Value<String?>? result,
    Value<String?>? error,
  }) {
    return ActivityStepsTableCompanion(
      localId: localId ?? this.localId,
      messageLocalId: messageLocalId ?? this.messageLocalId,
      stepOrder: stepOrder ?? this.stepOrder,
      stepId: stepId ?? this.stepId,
      kind: kind ?? this.kind,
      status: status ?? this.status,
      timestampMs: timestampMs ?? this.timestampMs,
      durationMs: durationMs ?? this.durationMs,
      textContent: textContent ?? this.textContent,
      toolName: toolName ?? this.toolName,
      arguments: arguments ?? this.arguments,
      result: result ?? this.result,
      error: error ?? this.error,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (localId.present) {
      map['local_id'] = Variable<int>(localId.value);
    }
    if (messageLocalId.present) {
      map['message_local_id'] = Variable<int>(messageLocalId.value);
    }
    if (stepOrder.present) {
      map['step_order'] = Variable<int>(stepOrder.value);
    }
    if (stepId.present) {
      map['step_id'] = Variable<String>(stepId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (timestampMs.present) {
      map['timestamp_ms'] = Variable<int>(timestampMs.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (textContent.present) {
      map['text_content'] = Variable<String>(textContent.value);
    }
    if (toolName.present) {
      map['tool_name'] = Variable<String>(toolName.value);
    }
    if (arguments.present) {
      map['arguments'] = Variable<String>(arguments.value);
    }
    if (result.present) {
      map['result'] = Variable<String>(result.value);
    }
    if (error.present) {
      map['error'] = Variable<String>(error.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ActivityStepsTableCompanion(')
          ..write('localId: $localId, ')
          ..write('messageLocalId: $messageLocalId, ')
          ..write('stepOrder: $stepOrder, ')
          ..write('stepId: $stepId, ')
          ..write('kind: $kind, ')
          ..write('status: $status, ')
          ..write('timestampMs: $timestampMs, ')
          ..write('durationMs: $durationMs, ')
          ..write('textContent: $textContent, ')
          ..write('toolName: $toolName, ')
          ..write('arguments: $arguments, ')
          ..write('result: $result, ')
          ..write('error: $error')
          ..write(')'))
        .toString();
  }
}

class $OutboxMessagesTableTable extends OutboxMessagesTable
    with TableInfo<$OutboxMessagesTableTable, OutboxMessageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxMessagesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _clientMessageIdMeta = const VerificationMeta(
    'clientMessageId',
  );
  @override
  late final GeneratedColumn<String> clientMessageId = GeneratedColumn<String>(
    'client_message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _inboxCardIdMeta = const VerificationMeta(
    'inboxCardId',
  );
  @override
  late final GeneratedColumn<int> inboxCardId = GeneratedColumn<int>(
    'inbox_card_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _canShowScreenMeta = const VerificationMeta(
    'canShowScreen',
  );
  @override
  late final GeneratedColumn<bool> canShowScreen = GeneratedColumn<bool>(
    'can_show_screen',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("can_show_screen" IN (0, 1))',
    ),
  );
  static const VerificationMeta _canControlPhoneMeta = const VerificationMeta(
    'canControlPhone',
  );
  @override
  late final GeneratedColumn<bool> canControlPhone = GeneratedColumn<bool>(
    'can_control_phone',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("can_control_phone" IN (0, 1))',
    ),
  );
  static const VerificationMeta _fromLiveMeta = const VerificationMeta(
    'fromLive',
  );
  @override
  late final GeneratedColumn<bool> fromLive = GeneratedColumn<bool>(
    'from_live',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("from_live" IN (0, 1))',
    ),
  );
  static const VerificationMeta _callContextJsonMeta = const VerificationMeta(
    'callContextJson',
  );
  @override
  late final GeneratedColumn<String> callContextJson = GeneratedColumn<String>(
    'call_context_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _spokenLinesJsonMeta = const VerificationMeta(
    'spokenLinesJson',
  );
  @override
  late final GeneratedColumn<String> spokenLinesJson = GeneratedColumn<String>(
    'spoken_lines_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _contentMeta = const VerificationMeta(
    'content',
  );
  @override
  late final GeneratedColumn<String> content = GeneratedColumn<String>(
    'content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hasAttachmentsMeta = const VerificationMeta(
    'hasAttachments',
  );
  @override
  late final GeneratedColumn<bool> hasAttachments = GeneratedColumn<bool>(
    'has_attachments',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_attachments" IN (0, 1))',
    ),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _errorMessageMeta = const VerificationMeta(
    'errorMessage',
  );
  @override
  late final GeneratedColumn<String> errorMessage = GeneratedColumn<String>(
    'error_message',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _attemptCountMeta = const VerificationMeta(
    'attemptCount',
  );
  @override
  late final GeneratedColumn<int> attemptCount = GeneratedColumn<int>(
    'attempt_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    clientMessageId,
    conversationId,
    inboxCardId,
    canShowScreen,
    canControlPhone,
    fromLive,
    callContextJson,
    spokenLinesJson,
    content,
    hasAttachments,
    status,
    errorMessage,
    attemptCount,
    createdAtMs,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox_messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxMessageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('client_message_id')) {
      context.handle(
        _clientMessageIdMeta,
        clientMessageId.isAcceptableOrUnknown(
          data['client_message_id']!,
          _clientMessageIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientMessageIdMeta);
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('inbox_card_id')) {
      context.handle(
        _inboxCardIdMeta,
        inboxCardId.isAcceptableOrUnknown(
          data['inbox_card_id']!,
          _inboxCardIdMeta,
        ),
      );
    }
    if (data.containsKey('can_show_screen')) {
      context.handle(
        _canShowScreenMeta,
        canShowScreen.isAcceptableOrUnknown(
          data['can_show_screen']!,
          _canShowScreenMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_canShowScreenMeta);
    }
    if (data.containsKey('can_control_phone')) {
      context.handle(
        _canControlPhoneMeta,
        canControlPhone.isAcceptableOrUnknown(
          data['can_control_phone']!,
          _canControlPhoneMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_canControlPhoneMeta);
    }
    if (data.containsKey('from_live')) {
      context.handle(
        _fromLiveMeta,
        fromLive.isAcceptableOrUnknown(data['from_live']!, _fromLiveMeta),
      );
    } else if (isInserting) {
      context.missing(_fromLiveMeta);
    }
    if (data.containsKey('call_context_json')) {
      context.handle(
        _callContextJsonMeta,
        callContextJson.isAcceptableOrUnknown(
          data['call_context_json']!,
          _callContextJsonMeta,
        ),
      );
    }
    if (data.containsKey('spoken_lines_json')) {
      context.handle(
        _spokenLinesJsonMeta,
        spokenLinesJson.isAcceptableOrUnknown(
          data['spoken_lines_json']!,
          _spokenLinesJsonMeta,
        ),
      );
    }
    if (data.containsKey('content')) {
      context.handle(
        _contentMeta,
        content.isAcceptableOrUnknown(data['content']!, _contentMeta),
      );
    } else if (isInserting) {
      context.missing(_contentMeta);
    }
    if (data.containsKey('has_attachments')) {
      context.handle(
        _hasAttachmentsMeta,
        hasAttachments.isAcceptableOrUnknown(
          data['has_attachments']!,
          _hasAttachmentsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hasAttachmentsMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('error_message')) {
      context.handle(
        _errorMessageMeta,
        errorMessage.isAcceptableOrUnknown(
          data['error_message']!,
          _errorMessageMeta,
        ),
      );
    }
    if (data.containsKey('attempt_count')) {
      context.handle(
        _attemptCountMeta,
        attemptCount.isAcceptableOrUnknown(
          data['attempt_count']!,
          _attemptCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_attemptCountMeta);
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtMsMeta);
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {clientMessageId};
  @override
  OutboxMessageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxMessageRow(
      clientMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_message_id'],
      )!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      inboxCardId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}inbox_card_id'],
      ),
      canShowScreen: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}can_show_screen'],
      )!,
      canControlPhone: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}can_control_phone'],
      )!,
      fromLive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}from_live'],
      )!,
      callContextJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}call_context_json'],
      ),
      spokenLinesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}spoken_lines_json'],
      ),
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
      hasAttachments: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_attachments'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      errorMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_message'],
      ),
      attemptCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempt_count'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $OutboxMessagesTableTable createAlias(String alias) {
    return $OutboxMessagesTableTable(attachedDatabase, alias);
  }
}

class OutboxMessageRow extends DataClass
    implements Insertable<OutboxMessageRow> {
  final String clientMessageId;
  final String conversationId;
  final int? inboxCardId;
  final bool canShowScreen;
  final bool canControlPhone;
  final bool fromLive;
  final String? callContextJson;
  final String? spokenLinesJson;
  final String content;
  final bool hasAttachments;
  final String status;
  final String? errorMessage;
  final int attemptCount;
  final int createdAtMs;
  final int updatedAtMs;
  const OutboxMessageRow({
    required this.clientMessageId,
    required this.conversationId,
    this.inboxCardId,
    required this.canShowScreen,
    required this.canControlPhone,
    required this.fromLive,
    this.callContextJson,
    this.spokenLinesJson,
    required this.content,
    required this.hasAttachments,
    required this.status,
    this.errorMessage,
    required this.attemptCount,
    required this.createdAtMs,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['client_message_id'] = Variable<String>(clientMessageId);
    map['conversation_id'] = Variable<String>(conversationId);
    if (!nullToAbsent || inboxCardId != null) {
      map['inbox_card_id'] = Variable<int>(inboxCardId);
    }
    map['can_show_screen'] = Variable<bool>(canShowScreen);
    map['can_control_phone'] = Variable<bool>(canControlPhone);
    map['from_live'] = Variable<bool>(fromLive);
    if (!nullToAbsent || callContextJson != null) {
      map['call_context_json'] = Variable<String>(callContextJson);
    }
    if (!nullToAbsent || spokenLinesJson != null) {
      map['spoken_lines_json'] = Variable<String>(spokenLinesJson);
    }
    map['content'] = Variable<String>(content);
    map['has_attachments'] = Variable<bool>(hasAttachments);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || errorMessage != null) {
      map['error_message'] = Variable<String>(errorMessage);
    }
    map['attempt_count'] = Variable<int>(attemptCount);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  OutboxMessagesTableCompanion toCompanion(bool nullToAbsent) {
    return OutboxMessagesTableCompanion(
      clientMessageId: Value(clientMessageId),
      conversationId: Value(conversationId),
      inboxCardId: inboxCardId == null && nullToAbsent
          ? const Value.absent()
          : Value(inboxCardId),
      canShowScreen: Value(canShowScreen),
      canControlPhone: Value(canControlPhone),
      fromLive: Value(fromLive),
      callContextJson: callContextJson == null && nullToAbsent
          ? const Value.absent()
          : Value(callContextJson),
      spokenLinesJson: spokenLinesJson == null && nullToAbsent
          ? const Value.absent()
          : Value(spokenLinesJson),
      content: Value(content),
      hasAttachments: Value(hasAttachments),
      status: Value(status),
      errorMessage: errorMessage == null && nullToAbsent
          ? const Value.absent()
          : Value(errorMessage),
      attemptCount: Value(attemptCount),
      createdAtMs: Value(createdAtMs),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory OutboxMessageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxMessageRow(
      clientMessageId: serializer.fromJson<String>(json['clientMessageId']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      inboxCardId: serializer.fromJson<int?>(json['inboxCardId']),
      canShowScreen: serializer.fromJson<bool>(json['canShowScreen']),
      canControlPhone: serializer.fromJson<bool>(json['canControlPhone']),
      fromLive: serializer.fromJson<bool>(json['fromLive']),
      callContextJson: serializer.fromJson<String?>(json['callContextJson']),
      spokenLinesJson: serializer.fromJson<String?>(json['spokenLinesJson']),
      content: serializer.fromJson<String>(json['content']),
      hasAttachments: serializer.fromJson<bool>(json['hasAttachments']),
      status: serializer.fromJson<String>(json['status']),
      errorMessage: serializer.fromJson<String?>(json['errorMessage']),
      attemptCount: serializer.fromJson<int>(json['attemptCount']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'clientMessageId': serializer.toJson<String>(clientMessageId),
      'conversationId': serializer.toJson<String>(conversationId),
      'inboxCardId': serializer.toJson<int?>(inboxCardId),
      'canShowScreen': serializer.toJson<bool>(canShowScreen),
      'canControlPhone': serializer.toJson<bool>(canControlPhone),
      'fromLive': serializer.toJson<bool>(fromLive),
      'callContextJson': serializer.toJson<String?>(callContextJson),
      'spokenLinesJson': serializer.toJson<String?>(spokenLinesJson),
      'content': serializer.toJson<String>(content),
      'hasAttachments': serializer.toJson<bool>(hasAttachments),
      'status': serializer.toJson<String>(status),
      'errorMessage': serializer.toJson<String?>(errorMessage),
      'attemptCount': serializer.toJson<int>(attemptCount),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  OutboxMessageRow copyWith({
    String? clientMessageId,
    String? conversationId,
    Value<int?> inboxCardId = const Value.absent(),
    bool? canShowScreen,
    bool? canControlPhone,
    bool? fromLive,
    Value<String?> callContextJson = const Value.absent(),
    Value<String?> spokenLinesJson = const Value.absent(),
    String? content,
    bool? hasAttachments,
    String? status,
    Value<String?> errorMessage = const Value.absent(),
    int? attemptCount,
    int? createdAtMs,
    int? updatedAtMs,
  }) => OutboxMessageRow(
    clientMessageId: clientMessageId ?? this.clientMessageId,
    conversationId: conversationId ?? this.conversationId,
    inboxCardId: inboxCardId.present ? inboxCardId.value : this.inboxCardId,
    canShowScreen: canShowScreen ?? this.canShowScreen,
    canControlPhone: canControlPhone ?? this.canControlPhone,
    fromLive: fromLive ?? this.fromLive,
    callContextJson: callContextJson.present
        ? callContextJson.value
        : this.callContextJson,
    spokenLinesJson: spokenLinesJson.present
        ? spokenLinesJson.value
        : this.spokenLinesJson,
    content: content ?? this.content,
    hasAttachments: hasAttachments ?? this.hasAttachments,
    status: status ?? this.status,
    errorMessage: errorMessage.present ? errorMessage.value : this.errorMessage,
    attemptCount: attemptCount ?? this.attemptCount,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  OutboxMessageRow copyWithCompanion(OutboxMessagesTableCompanion data) {
    return OutboxMessageRow(
      clientMessageId: data.clientMessageId.present
          ? data.clientMessageId.value
          : this.clientMessageId,
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
      inboxCardId: data.inboxCardId.present
          ? data.inboxCardId.value
          : this.inboxCardId,
      canShowScreen: data.canShowScreen.present
          ? data.canShowScreen.value
          : this.canShowScreen,
      canControlPhone: data.canControlPhone.present
          ? data.canControlPhone.value
          : this.canControlPhone,
      fromLive: data.fromLive.present ? data.fromLive.value : this.fromLive,
      callContextJson: data.callContextJson.present
          ? data.callContextJson.value
          : this.callContextJson,
      spokenLinesJson: data.spokenLinesJson.present
          ? data.spokenLinesJson.value
          : this.spokenLinesJson,
      content: data.content.present ? data.content.value : this.content,
      hasAttachments: data.hasAttachments.present
          ? data.hasAttachments.value
          : this.hasAttachments,
      status: data.status.present ? data.status.value : this.status,
      errorMessage: data.errorMessage.present
          ? data.errorMessage.value
          : this.errorMessage,
      attemptCount: data.attemptCount.present
          ? data.attemptCount.value
          : this.attemptCount,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxMessageRow(')
          ..write('clientMessageId: $clientMessageId, ')
          ..write('conversationId: $conversationId, ')
          ..write('inboxCardId: $inboxCardId, ')
          ..write('canShowScreen: $canShowScreen, ')
          ..write('canControlPhone: $canControlPhone, ')
          ..write('fromLive: $fromLive, ')
          ..write('callContextJson: $callContextJson, ')
          ..write('spokenLinesJson: $spokenLinesJson, ')
          ..write('content: $content, ')
          ..write('hasAttachments: $hasAttachments, ')
          ..write('status: $status, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('attemptCount: $attemptCount, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    clientMessageId,
    conversationId,
    inboxCardId,
    canShowScreen,
    canControlPhone,
    fromLive,
    callContextJson,
    spokenLinesJson,
    content,
    hasAttachments,
    status,
    errorMessage,
    attemptCount,
    createdAtMs,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxMessageRow &&
          other.clientMessageId == this.clientMessageId &&
          other.conversationId == this.conversationId &&
          other.inboxCardId == this.inboxCardId &&
          other.canShowScreen == this.canShowScreen &&
          other.canControlPhone == this.canControlPhone &&
          other.fromLive == this.fromLive &&
          other.callContextJson == this.callContextJson &&
          other.spokenLinesJson == this.spokenLinesJson &&
          other.content == this.content &&
          other.hasAttachments == this.hasAttachments &&
          other.status == this.status &&
          other.errorMessage == this.errorMessage &&
          other.attemptCount == this.attemptCount &&
          other.createdAtMs == this.createdAtMs &&
          other.updatedAtMs == this.updatedAtMs);
}

class OutboxMessagesTableCompanion extends UpdateCompanion<OutboxMessageRow> {
  final Value<String> clientMessageId;
  final Value<String> conversationId;
  final Value<int?> inboxCardId;
  final Value<bool> canShowScreen;
  final Value<bool> canControlPhone;
  final Value<bool> fromLive;
  final Value<String?> callContextJson;
  final Value<String?> spokenLinesJson;
  final Value<String> content;
  final Value<bool> hasAttachments;
  final Value<String> status;
  final Value<String?> errorMessage;
  final Value<int> attemptCount;
  final Value<int> createdAtMs;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const OutboxMessagesTableCompanion({
    this.clientMessageId = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.inboxCardId = const Value.absent(),
    this.canShowScreen = const Value.absent(),
    this.canControlPhone = const Value.absent(),
    this.fromLive = const Value.absent(),
    this.callContextJson = const Value.absent(),
    this.spokenLinesJson = const Value.absent(),
    this.content = const Value.absent(),
    this.hasAttachments = const Value.absent(),
    this.status = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.attemptCount = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OutboxMessagesTableCompanion.insert({
    required String clientMessageId,
    required String conversationId,
    this.inboxCardId = const Value.absent(),
    required bool canShowScreen,
    required bool canControlPhone,
    required bool fromLive,
    this.callContextJson = const Value.absent(),
    this.spokenLinesJson = const Value.absent(),
    required String content,
    required bool hasAttachments,
    required String status,
    this.errorMessage = const Value.absent(),
    required int attemptCount,
    required int createdAtMs,
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : clientMessageId = Value(clientMessageId),
       conversationId = Value(conversationId),
       canShowScreen = Value(canShowScreen),
       canControlPhone = Value(canControlPhone),
       fromLive = Value(fromLive),
       content = Value(content),
       hasAttachments = Value(hasAttachments),
       status = Value(status),
       attemptCount = Value(attemptCount),
       createdAtMs = Value(createdAtMs),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<OutboxMessageRow> custom({
    Expression<String>? clientMessageId,
    Expression<String>? conversationId,
    Expression<int>? inboxCardId,
    Expression<bool>? canShowScreen,
    Expression<bool>? canControlPhone,
    Expression<bool>? fromLive,
    Expression<String>? callContextJson,
    Expression<String>? spokenLinesJson,
    Expression<String>? content,
    Expression<bool>? hasAttachments,
    Expression<String>? status,
    Expression<String>? errorMessage,
    Expression<int>? attemptCount,
    Expression<int>? createdAtMs,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (clientMessageId != null) 'client_message_id': clientMessageId,
      if (conversationId != null) 'conversation_id': conversationId,
      if (inboxCardId != null) 'inbox_card_id': inboxCardId,
      if (canShowScreen != null) 'can_show_screen': canShowScreen,
      if (canControlPhone != null) 'can_control_phone': canControlPhone,
      if (fromLive != null) 'from_live': fromLive,
      if (callContextJson != null) 'call_context_json': callContextJson,
      if (spokenLinesJson != null) 'spoken_lines_json': spokenLinesJson,
      if (content != null) 'content': content,
      if (hasAttachments != null) 'has_attachments': hasAttachments,
      if (status != null) 'status': status,
      if (errorMessage != null) 'error_message': errorMessage,
      if (attemptCount != null) 'attempt_count': attemptCount,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OutboxMessagesTableCompanion copyWith({
    Value<String>? clientMessageId,
    Value<String>? conversationId,
    Value<int?>? inboxCardId,
    Value<bool>? canShowScreen,
    Value<bool>? canControlPhone,
    Value<bool>? fromLive,
    Value<String?>? callContextJson,
    Value<String?>? spokenLinesJson,
    Value<String>? content,
    Value<bool>? hasAttachments,
    Value<String>? status,
    Value<String?>? errorMessage,
    Value<int>? attemptCount,
    Value<int>? createdAtMs,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return OutboxMessagesTableCompanion(
      clientMessageId: clientMessageId ?? this.clientMessageId,
      conversationId: conversationId ?? this.conversationId,
      inboxCardId: inboxCardId ?? this.inboxCardId,
      canShowScreen: canShowScreen ?? this.canShowScreen,
      canControlPhone: canControlPhone ?? this.canControlPhone,
      fromLive: fromLive ?? this.fromLive,
      callContextJson: callContextJson ?? this.callContextJson,
      spokenLinesJson: spokenLinesJson ?? this.spokenLinesJson,
      content: content ?? this.content,
      hasAttachments: hasAttachments ?? this.hasAttachments,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
      attemptCount: attemptCount ?? this.attemptCount,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (clientMessageId.present) {
      map['client_message_id'] = Variable<String>(clientMessageId.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (inboxCardId.present) {
      map['inbox_card_id'] = Variable<int>(inboxCardId.value);
    }
    if (canShowScreen.present) {
      map['can_show_screen'] = Variable<bool>(canShowScreen.value);
    }
    if (canControlPhone.present) {
      map['can_control_phone'] = Variable<bool>(canControlPhone.value);
    }
    if (fromLive.present) {
      map['from_live'] = Variable<bool>(fromLive.value);
    }
    if (callContextJson.present) {
      map['call_context_json'] = Variable<String>(callContextJson.value);
    }
    if (spokenLinesJson.present) {
      map['spoken_lines_json'] = Variable<String>(spokenLinesJson.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
    }
    if (hasAttachments.present) {
      map['has_attachments'] = Variable<bool>(hasAttachments.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (errorMessage.present) {
      map['error_message'] = Variable<String>(errorMessage.value);
    }
    if (attemptCount.present) {
      map['attempt_count'] = Variable<int>(attemptCount.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxMessagesTableCompanion(')
          ..write('clientMessageId: $clientMessageId, ')
          ..write('conversationId: $conversationId, ')
          ..write('inboxCardId: $inboxCardId, ')
          ..write('canShowScreen: $canShowScreen, ')
          ..write('canControlPhone: $canControlPhone, ')
          ..write('fromLive: $fromLive, ')
          ..write('callContextJson: $callContextJson, ')
          ..write('spokenLinesJson: $spokenLinesJson, ')
          ..write('content: $content, ')
          ..write('hasAttachments: $hasAttachments, ')
          ..write('status: $status, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('attemptCount: $attemptCount, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxAttachmentsTableTable extends OutboxAttachmentsTable
    with TableInfo<$OutboxAttachmentsTableTable, OutboxAttachmentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxAttachmentsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _clientMessageIdMeta = const VerificationMeta(
    'clientMessageId',
  );
  @override
  late final GeneratedColumn<String> clientMessageId = GeneratedColumn<String>(
    'client_message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES outbox_messages (client_message_id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _inlineImageMeta = const VerificationMeta(
    'inlineImage',
  );
  @override
  late final GeneratedColumn<bool> inlineImage = GeneratedColumn<bool>(
    'inline_image',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("inline_image" IN (0, 1))',
    ),
  );
  static const VerificationMeta _bytesMeta = const VerificationMeta('bytes');
  @override
  late final GeneratedColumn<Uint8List> bytes = GeneratedColumn<Uint8List>(
    'bytes',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    clientMessageId,
    position,
    name,
    mimeType,
    inlineImage,
    bytes,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox_attachments';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxAttachmentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('client_message_id')) {
      context.handle(
        _clientMessageIdMeta,
        clientMessageId.isAcceptableOrUnknown(
          data['client_message_id']!,
          _clientMessageIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientMessageIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_mimeTypeMeta);
    }
    if (data.containsKey('inline_image')) {
      context.handle(
        _inlineImageMeta,
        inlineImage.isAcceptableOrUnknown(
          data['inline_image']!,
          _inlineImageMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_inlineImageMeta);
    }
    if (data.containsKey('bytes')) {
      context.handle(
        _bytesMeta,
        bytes.isAcceptableOrUnknown(data['bytes']!, _bytesMeta),
      );
    } else if (isInserting) {
      context.missing(_bytesMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {clientMessageId, position};
  @override
  OutboxAttachmentRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxAttachmentRow(
      clientMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_message_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      )!,
      inlineImage: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}inline_image'],
      )!,
      bytes: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}bytes'],
      )!,
    );
  }

  @override
  $OutboxAttachmentsTableTable createAlias(String alias) {
    return $OutboxAttachmentsTableTable(attachedDatabase, alias);
  }
}

class OutboxAttachmentRow extends DataClass
    implements Insertable<OutboxAttachmentRow> {
  final String clientMessageId;
  final int position;
  final String name;
  final String mimeType;
  final bool inlineImage;
  final Uint8List bytes;
  const OutboxAttachmentRow({
    required this.clientMessageId,
    required this.position,
    required this.name,
    required this.mimeType,
    required this.inlineImage,
    required this.bytes,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['client_message_id'] = Variable<String>(clientMessageId);
    map['position'] = Variable<int>(position);
    map['name'] = Variable<String>(name);
    map['mime_type'] = Variable<String>(mimeType);
    map['inline_image'] = Variable<bool>(inlineImage);
    map['bytes'] = Variable<Uint8List>(bytes);
    return map;
  }

  OutboxAttachmentsTableCompanion toCompanion(bool nullToAbsent) {
    return OutboxAttachmentsTableCompanion(
      clientMessageId: Value(clientMessageId),
      position: Value(position),
      name: Value(name),
      mimeType: Value(mimeType),
      inlineImage: Value(inlineImage),
      bytes: Value(bytes),
    );
  }

  factory OutboxAttachmentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxAttachmentRow(
      clientMessageId: serializer.fromJson<String>(json['clientMessageId']),
      position: serializer.fromJson<int>(json['position']),
      name: serializer.fromJson<String>(json['name']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      inlineImage: serializer.fromJson<bool>(json['inlineImage']),
      bytes: serializer.fromJson<Uint8List>(json['bytes']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'clientMessageId': serializer.toJson<String>(clientMessageId),
      'position': serializer.toJson<int>(position),
      'name': serializer.toJson<String>(name),
      'mimeType': serializer.toJson<String>(mimeType),
      'inlineImage': serializer.toJson<bool>(inlineImage),
      'bytes': serializer.toJson<Uint8List>(bytes),
    };
  }

  OutboxAttachmentRow copyWith({
    String? clientMessageId,
    int? position,
    String? name,
    String? mimeType,
    bool? inlineImage,
    Uint8List? bytes,
  }) => OutboxAttachmentRow(
    clientMessageId: clientMessageId ?? this.clientMessageId,
    position: position ?? this.position,
    name: name ?? this.name,
    mimeType: mimeType ?? this.mimeType,
    inlineImage: inlineImage ?? this.inlineImage,
    bytes: bytes ?? this.bytes,
  );
  OutboxAttachmentRow copyWithCompanion(OutboxAttachmentsTableCompanion data) {
    return OutboxAttachmentRow(
      clientMessageId: data.clientMessageId.present
          ? data.clientMessageId.value
          : this.clientMessageId,
      position: data.position.present ? data.position.value : this.position,
      name: data.name.present ? data.name.value : this.name,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      inlineImage: data.inlineImage.present
          ? data.inlineImage.value
          : this.inlineImage,
      bytes: data.bytes.present ? data.bytes.value : this.bytes,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxAttachmentRow(')
          ..write('clientMessageId: $clientMessageId, ')
          ..write('position: $position, ')
          ..write('name: $name, ')
          ..write('mimeType: $mimeType, ')
          ..write('inlineImage: $inlineImage, ')
          ..write('bytes: $bytes')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    clientMessageId,
    position,
    name,
    mimeType,
    inlineImage,
    $driftBlobEquality.hash(bytes),
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxAttachmentRow &&
          other.clientMessageId == this.clientMessageId &&
          other.position == this.position &&
          other.name == this.name &&
          other.mimeType == this.mimeType &&
          other.inlineImage == this.inlineImage &&
          $driftBlobEquality.equals(other.bytes, this.bytes));
}

class OutboxAttachmentsTableCompanion
    extends UpdateCompanion<OutboxAttachmentRow> {
  final Value<String> clientMessageId;
  final Value<int> position;
  final Value<String> name;
  final Value<String> mimeType;
  final Value<bool> inlineImage;
  final Value<Uint8List> bytes;
  final Value<int> rowid;
  const OutboxAttachmentsTableCompanion({
    this.clientMessageId = const Value.absent(),
    this.position = const Value.absent(),
    this.name = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.inlineImage = const Value.absent(),
    this.bytes = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OutboxAttachmentsTableCompanion.insert({
    required String clientMessageId,
    required int position,
    required String name,
    required String mimeType,
    required bool inlineImage,
    required Uint8List bytes,
    this.rowid = const Value.absent(),
  }) : clientMessageId = Value(clientMessageId),
       position = Value(position),
       name = Value(name),
       mimeType = Value(mimeType),
       inlineImage = Value(inlineImage),
       bytes = Value(bytes);
  static Insertable<OutboxAttachmentRow> custom({
    Expression<String>? clientMessageId,
    Expression<int>? position,
    Expression<String>? name,
    Expression<String>? mimeType,
    Expression<bool>? inlineImage,
    Expression<Uint8List>? bytes,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (clientMessageId != null) 'client_message_id': clientMessageId,
      if (position != null) 'position': position,
      if (name != null) 'name': name,
      if (mimeType != null) 'mime_type': mimeType,
      if (inlineImage != null) 'inline_image': inlineImage,
      if (bytes != null) 'bytes': bytes,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OutboxAttachmentsTableCompanion copyWith({
    Value<String>? clientMessageId,
    Value<int>? position,
    Value<String>? name,
    Value<String>? mimeType,
    Value<bool>? inlineImage,
    Value<Uint8List>? bytes,
    Value<int>? rowid,
  }) {
    return OutboxAttachmentsTableCompanion(
      clientMessageId: clientMessageId ?? this.clientMessageId,
      position: position ?? this.position,
      name: name ?? this.name,
      mimeType: mimeType ?? this.mimeType,
      inlineImage: inlineImage ?? this.inlineImage,
      bytes: bytes ?? this.bytes,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (clientMessageId.present) {
      map['client_message_id'] = Variable<String>(clientMessageId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (inlineImage.present) {
      map['inline_image'] = Variable<bool>(inlineImage.value);
    }
    if (bytes.present) {
      map['bytes'] = Variable<Uint8List>(bytes.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxAttachmentsTableCompanion(')
          ..write('clientMessageId: $clientMessageId, ')
          ..write('position: $position, ')
          ..write('name: $name, ')
          ..write('mimeType: $mimeType, ')
          ..write('inlineImage: $inlineImage, ')
          ..write('bytes: $bytes, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $InboxCardsTableTable extends InboxCardsTable
    with TableInfo<$InboxCardsTableTable, InboxCardRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $InboxCardsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _cardIdMeta = const VerificationMeta('cardId');
  @override
  late final GeneratedColumn<int> cardId = GeneratedColumn<int>(
    'card_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _contentMeta = const VerificationMeta(
    'content',
  );
  @override
  late final GeneratedColumn<String> content = GeneratedColumn<String>(
    'content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isReadMeta = const VerificationMeta('isRead');
  @override
  late final GeneratedColumn<bool> isRead = GeneratedColumn<bool>(
    'is_read',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_read" IN (0, 1))',
    ),
  );
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    cardId,
    title,
    content,
    createdAtMs,
    isRead,
    conversationId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'inbox_cards';
  @override
  VerificationContext validateIntegrity(
    Insertable<InboxCardRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('card_id')) {
      context.handle(
        _cardIdMeta,
        cardId.isAcceptableOrUnknown(data['card_id']!, _cardIdMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('content')) {
      context.handle(
        _contentMeta,
        content.isAcceptableOrUnknown(data['content']!, _contentMeta),
      );
    } else if (isInserting) {
      context.missing(_contentMeta);
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtMsMeta);
    }
    if (data.containsKey('is_read')) {
      context.handle(
        _isReadMeta,
        isRead.isAcceptableOrUnknown(data['is_read']!, _isReadMeta),
      );
    } else if (isInserting) {
      context.missing(_isReadMeta);
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {cardId};
  @override
  InboxCardRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return InboxCardRow(
      cardId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}card_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      ),
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
      isRead: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_read'],
      )!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      ),
    );
  }

  @override
  $InboxCardsTableTable createAlias(String alias) {
    return $InboxCardsTableTable(attachedDatabase, alias);
  }
}

class InboxCardRow extends DataClass implements Insertable<InboxCardRow> {
  final int cardId;
  final String? title;
  final String content;
  final int createdAtMs;
  final bool isRead;
  final String? conversationId;
  const InboxCardRow({
    required this.cardId,
    this.title,
    required this.content,
    required this.createdAtMs,
    required this.isRead,
    this.conversationId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['card_id'] = Variable<int>(cardId);
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    map['content'] = Variable<String>(content);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    map['is_read'] = Variable<bool>(isRead);
    if (!nullToAbsent || conversationId != null) {
      map['conversation_id'] = Variable<String>(conversationId);
    }
    return map;
  }

  InboxCardsTableCompanion toCompanion(bool nullToAbsent) {
    return InboxCardsTableCompanion(
      cardId: Value(cardId),
      title: title == null && nullToAbsent
          ? const Value.absent()
          : Value(title),
      content: Value(content),
      createdAtMs: Value(createdAtMs),
      isRead: Value(isRead),
      conversationId: conversationId == null && nullToAbsent
          ? const Value.absent()
          : Value(conversationId),
    );
  }

  factory InboxCardRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return InboxCardRow(
      cardId: serializer.fromJson<int>(json['cardId']),
      title: serializer.fromJson<String?>(json['title']),
      content: serializer.fromJson<String>(json['content']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
      isRead: serializer.fromJson<bool>(json['isRead']),
      conversationId: serializer.fromJson<String?>(json['conversationId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'cardId': serializer.toJson<int>(cardId),
      'title': serializer.toJson<String?>(title),
      'content': serializer.toJson<String>(content),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
      'isRead': serializer.toJson<bool>(isRead),
      'conversationId': serializer.toJson<String?>(conversationId),
    };
  }

  InboxCardRow copyWith({
    int? cardId,
    Value<String?> title = const Value.absent(),
    String? content,
    int? createdAtMs,
    bool? isRead,
    Value<String?> conversationId = const Value.absent(),
  }) => InboxCardRow(
    cardId: cardId ?? this.cardId,
    title: title.present ? title.value : this.title,
    content: content ?? this.content,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    isRead: isRead ?? this.isRead,
    conversationId: conversationId.present
        ? conversationId.value
        : this.conversationId,
  );
  InboxCardRow copyWithCompanion(InboxCardsTableCompanion data) {
    return InboxCardRow(
      cardId: data.cardId.present ? data.cardId.value : this.cardId,
      title: data.title.present ? data.title.value : this.title,
      content: data.content.present ? data.content.value : this.content,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
      isRead: data.isRead.present ? data.isRead.value : this.isRead,
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('InboxCardRow(')
          ..write('cardId: $cardId, ')
          ..write('title: $title, ')
          ..write('content: $content, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('isRead: $isRead, ')
          ..write('conversationId: $conversationId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(cardId, title, content, createdAtMs, isRead, conversationId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is InboxCardRow &&
          other.cardId == this.cardId &&
          other.title == this.title &&
          other.content == this.content &&
          other.createdAtMs == this.createdAtMs &&
          other.isRead == this.isRead &&
          other.conversationId == this.conversationId);
}

class InboxCardsTableCompanion extends UpdateCompanion<InboxCardRow> {
  final Value<int> cardId;
  final Value<String?> title;
  final Value<String> content;
  final Value<int> createdAtMs;
  final Value<bool> isRead;
  final Value<String?> conversationId;
  const InboxCardsTableCompanion({
    this.cardId = const Value.absent(),
    this.title = const Value.absent(),
    this.content = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.isRead = const Value.absent(),
    this.conversationId = const Value.absent(),
  });
  InboxCardsTableCompanion.insert({
    this.cardId = const Value.absent(),
    this.title = const Value.absent(),
    required String content,
    required int createdAtMs,
    required bool isRead,
    this.conversationId = const Value.absent(),
  }) : content = Value(content),
       createdAtMs = Value(createdAtMs),
       isRead = Value(isRead);
  static Insertable<InboxCardRow> custom({
    Expression<int>? cardId,
    Expression<String>? title,
    Expression<String>? content,
    Expression<int>? createdAtMs,
    Expression<bool>? isRead,
    Expression<String>? conversationId,
  }) {
    return RawValuesInsertable({
      if (cardId != null) 'card_id': cardId,
      if (title != null) 'title': title,
      if (content != null) 'content': content,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (isRead != null) 'is_read': isRead,
      if (conversationId != null) 'conversation_id': conversationId,
    });
  }

  InboxCardsTableCompanion copyWith({
    Value<int>? cardId,
    Value<String?>? title,
    Value<String>? content,
    Value<int>? createdAtMs,
    Value<bool>? isRead,
    Value<String?>? conversationId,
  }) {
    return InboxCardsTableCompanion(
      cardId: cardId ?? this.cardId,
      title: title ?? this.title,
      content: content ?? this.content,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      isRead: isRead ?? this.isRead,
      conversationId: conversationId ?? this.conversationId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (cardId.present) {
      map['card_id'] = Variable<int>(cardId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (isRead.present) {
      map['is_read'] = Variable<bool>(isRead.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('InboxCardsTableCompanion(')
          ..write('cardId: $cardId, ')
          ..write('title: $title, ')
          ..write('content: $content, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('isRead: $isRead, ')
          ..write('conversationId: $conversationId')
          ..write(')'))
        .toString();
  }
}

class $InboxReadStateTableTable extends InboxReadStateTable
    with TableInfo<$InboxReadStateTableTable, InboxReadStateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $InboxReadStateTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _throughIdMeta = const VerificationMeta(
    'throughId',
  );
  @override
  late final GeneratedColumn<int> throughId = GeneratedColumn<int>(
    'through_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pendingMeta = const VerificationMeta(
    'pending',
  );
  @override
  late final GeneratedColumn<bool> pending = GeneratedColumn<bool>(
    'pending',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("pending" IN (0, 1))',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [id, throughId, pending];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'inbox_read_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<InboxReadStateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('through_id')) {
      context.handle(
        _throughIdMeta,
        throughId.isAcceptableOrUnknown(data['through_id']!, _throughIdMeta),
      );
    } else if (isInserting) {
      context.missing(_throughIdMeta);
    }
    if (data.containsKey('pending')) {
      context.handle(
        _pendingMeta,
        pending.isAcceptableOrUnknown(data['pending']!, _pendingMeta),
      );
    } else if (isInserting) {
      context.missing(_pendingMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  InboxReadStateRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return InboxReadStateRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      throughId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}through_id'],
      )!,
      pending: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}pending'],
      )!,
    );
  }

  @override
  $InboxReadStateTableTable createAlias(String alias) {
    return $InboxReadStateTableTable(attachedDatabase, alias);
  }
}

class InboxReadStateRow extends DataClass
    implements Insertable<InboxReadStateRow> {
  final int id;
  final int throughId;
  final bool pending;
  const InboxReadStateRow({
    required this.id,
    required this.throughId,
    required this.pending,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['through_id'] = Variable<int>(throughId);
    map['pending'] = Variable<bool>(pending);
    return map;
  }

  InboxReadStateTableCompanion toCompanion(bool nullToAbsent) {
    return InboxReadStateTableCompanion(
      id: Value(id),
      throughId: Value(throughId),
      pending: Value(pending),
    );
  }

  factory InboxReadStateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return InboxReadStateRow(
      id: serializer.fromJson<int>(json['id']),
      throughId: serializer.fromJson<int>(json['throughId']),
      pending: serializer.fromJson<bool>(json['pending']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'throughId': serializer.toJson<int>(throughId),
      'pending': serializer.toJson<bool>(pending),
    };
  }

  InboxReadStateRow copyWith({int? id, int? throughId, bool? pending}) =>
      InboxReadStateRow(
        id: id ?? this.id,
        throughId: throughId ?? this.throughId,
        pending: pending ?? this.pending,
      );
  InboxReadStateRow copyWithCompanion(InboxReadStateTableCompanion data) {
    return InboxReadStateRow(
      id: data.id.present ? data.id.value : this.id,
      throughId: data.throughId.present ? data.throughId.value : this.throughId,
      pending: data.pending.present ? data.pending.value : this.pending,
    );
  }

  @override
  String toString() {
    return (StringBuffer('InboxReadStateRow(')
          ..write('id: $id, ')
          ..write('throughId: $throughId, ')
          ..write('pending: $pending')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, throughId, pending);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is InboxReadStateRow &&
          other.id == this.id &&
          other.throughId == this.throughId &&
          other.pending == this.pending);
}

class InboxReadStateTableCompanion extends UpdateCompanion<InboxReadStateRow> {
  final Value<int> id;
  final Value<int> throughId;
  final Value<bool> pending;
  const InboxReadStateTableCompanion({
    this.id = const Value.absent(),
    this.throughId = const Value.absent(),
    this.pending = const Value.absent(),
  });
  InboxReadStateTableCompanion.insert({
    this.id = const Value.absent(),
    required int throughId,
    required bool pending,
  }) : throughId = Value(throughId),
       pending = Value(pending);
  static Insertable<InboxReadStateRow> custom({
    Expression<int>? id,
    Expression<int>? throughId,
    Expression<bool>? pending,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (throughId != null) 'through_id': throughId,
      if (pending != null) 'pending': pending,
    });
  }

  InboxReadStateTableCompanion copyWith({
    Value<int>? id,
    Value<int>? throughId,
    Value<bool>? pending,
  }) {
    return InboxReadStateTableCompanion(
      id: id ?? this.id,
      throughId: throughId ?? this.throughId,
      pending: pending ?? this.pending,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (throughId.present) {
      map['through_id'] = Variable<int>(throughId.value);
    }
    if (pending.present) {
      map['pending'] = Variable<bool>(pending.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('InboxReadStateTableCompanion(')
          ..write('id: $id, ')
          ..write('throughId: $throughId, ')
          ..write('pending: $pending')
          ..write(')'))
        .toString();
  }
}

class $SyncPositionTableTable extends SyncPositionTable
    with TableInfo<$SyncPositionTableTable, SyncPositionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncPositionTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _conversationCursorMeta =
      const VerificationMeta('conversationCursor');
  @override
  late final GeneratedColumn<String> conversationCursor =
      GeneratedColumn<String>(
        'conversation_cursor',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _inboxRevisionMeta = const VerificationMeta(
    'inboxRevision',
  );
  @override
  late final GeneratedColumn<int> inboxRevision = GeneratedColumn<int>(
    'inbox_revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [id, conversationCursor, inboxRevision];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_position';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncPositionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('conversation_cursor')) {
      context.handle(
        _conversationCursorMeta,
        conversationCursor.isAcceptableOrUnknown(
          data['conversation_cursor']!,
          _conversationCursorMeta,
        ),
      );
    }
    if (data.containsKey('inbox_revision')) {
      context.handle(
        _inboxRevisionMeta,
        inboxRevision.isAcceptableOrUnknown(
          data['inbox_revision']!,
          _inboxRevisionMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncPositionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncPositionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      conversationCursor: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_cursor'],
      ),
      inboxRevision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}inbox_revision'],
      )!,
    );
  }

  @override
  $SyncPositionTableTable createAlias(String alias) {
    return $SyncPositionTableTable(attachedDatabase, alias);
  }
}

class SyncPositionRow extends DataClass implements Insertable<SyncPositionRow> {
  final int id;
  final String? conversationCursor;
  final int inboxRevision;
  const SyncPositionRow({
    required this.id,
    this.conversationCursor,
    required this.inboxRevision,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || conversationCursor != null) {
      map['conversation_cursor'] = Variable<String>(conversationCursor);
    }
    map['inbox_revision'] = Variable<int>(inboxRevision);
    return map;
  }

  SyncPositionTableCompanion toCompanion(bool nullToAbsent) {
    return SyncPositionTableCompanion(
      id: Value(id),
      conversationCursor: conversationCursor == null && nullToAbsent
          ? const Value.absent()
          : Value(conversationCursor),
      inboxRevision: Value(inboxRevision),
    );
  }

  factory SyncPositionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncPositionRow(
      id: serializer.fromJson<int>(json['id']),
      conversationCursor: serializer.fromJson<String?>(
        json['conversationCursor'],
      ),
      inboxRevision: serializer.fromJson<int>(json['inboxRevision']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'conversationCursor': serializer.toJson<String?>(conversationCursor),
      'inboxRevision': serializer.toJson<int>(inboxRevision),
    };
  }

  SyncPositionRow copyWith({
    int? id,
    Value<String?> conversationCursor = const Value.absent(),
    int? inboxRevision,
  }) => SyncPositionRow(
    id: id ?? this.id,
    conversationCursor: conversationCursor.present
        ? conversationCursor.value
        : this.conversationCursor,
    inboxRevision: inboxRevision ?? this.inboxRevision,
  );
  SyncPositionRow copyWithCompanion(SyncPositionTableCompanion data) {
    return SyncPositionRow(
      id: data.id.present ? data.id.value : this.id,
      conversationCursor: data.conversationCursor.present
          ? data.conversationCursor.value
          : this.conversationCursor,
      inboxRevision: data.inboxRevision.present
          ? data.inboxRevision.value
          : this.inboxRevision,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncPositionRow(')
          ..write('id: $id, ')
          ..write('conversationCursor: $conversationCursor, ')
          ..write('inboxRevision: $inboxRevision')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, conversationCursor, inboxRevision);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncPositionRow &&
          other.id == this.id &&
          other.conversationCursor == this.conversationCursor &&
          other.inboxRevision == this.inboxRevision);
}

class SyncPositionTableCompanion extends UpdateCompanion<SyncPositionRow> {
  final Value<int> id;
  final Value<String?> conversationCursor;
  final Value<int> inboxRevision;
  const SyncPositionTableCompanion({
    this.id = const Value.absent(),
    this.conversationCursor = const Value.absent(),
    this.inboxRevision = const Value.absent(),
  });
  SyncPositionTableCompanion.insert({
    this.id = const Value.absent(),
    this.conversationCursor = const Value.absent(),
    this.inboxRevision = const Value.absent(),
  });
  static Insertable<SyncPositionRow> custom({
    Expression<int>? id,
    Expression<String>? conversationCursor,
    Expression<int>? inboxRevision,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (conversationCursor != null) 'conversation_cursor': conversationCursor,
      if (inboxRevision != null) 'inbox_revision': inboxRevision,
    });
  }

  SyncPositionTableCompanion copyWith({
    Value<int>? id,
    Value<String?>? conversationCursor,
    Value<int>? inboxRevision,
  }) {
    return SyncPositionTableCompanion(
      id: id ?? this.id,
      conversationCursor: conversationCursor ?? this.conversationCursor,
      inboxRevision: inboxRevision ?? this.inboxRevision,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (conversationCursor.present) {
      map['conversation_cursor'] = Variable<String>(conversationCursor.value);
    }
    if (inboxRevision.present) {
      map['inbox_revision'] = Variable<int>(inboxRevision.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncPositionTableCompanion(')
          ..write('id: $id, ')
          ..write('conversationCursor: $conversationCursor, ')
          ..write('inboxRevision: $inboxRevision')
          ..write(')'))
        .toString();
  }
}

abstract class _$ApolloDatabase extends GeneratedDatabase {
  _$ApolloDatabase(QueryExecutor e) : super(e);
  $ApolloDatabaseManager get managers => $ApolloDatabaseManager(this);
  late final $ConversationsTableTable conversationsTable =
      $ConversationsTableTable(this);
  late final $MessagesTableTable messagesTable = $MessagesTableTable(this);
  late final $ActivityStepsTableTable activityStepsTable =
      $ActivityStepsTableTable(this);
  late final $OutboxMessagesTableTable outboxMessagesTable =
      $OutboxMessagesTableTable(this);
  late final $OutboxAttachmentsTableTable outboxAttachmentsTable =
      $OutboxAttachmentsTableTable(this);
  late final $InboxCardsTableTable inboxCardsTable = $InboxCardsTableTable(
    this,
  );
  late final $InboxReadStateTableTable inboxReadStateTable =
      $InboxReadStateTableTable(this);
  late final $SyncPositionTableTable syncPositionTable =
      $SyncPositionTableTable(this);
  late final Index idxConversationsUpdatedAt = Index(
    'idx_conversations_updated_at',
    'CREATE INDEX idx_conversations_updated_at ON conversations (updated_at_ms)',
  );
  late final Index idxMessagesConversationOrder = Index(
    'idx_messages_conversation_order',
    'CREATE INDEX idx_messages_conversation_order ON messages (conversation_id, server_message_id, created_at_ms, local_id)',
  );
  late final Index idxActivityStepsMessageOrder = Index(
    'idx_activity_steps_message_order',
    'CREATE INDEX idx_activity_steps_message_order ON activity_steps (message_local_id, step_order)',
  );
  late final Index idxOutboxConversationCreated = Index(
    'idx_outbox_conversation_created',
    'CREATE INDEX idx_outbox_conversation_created ON outbox_messages (conversation_id, created_at_ms)',
  );
  late final Index idxOutboxStatusCreated = Index(
    'idx_outbox_status_created',
    'CREATE INDEX idx_outbox_status_created ON outbox_messages (status, created_at_ms)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    conversationsTable,
    messagesTable,
    activityStepsTable,
    outboxMessagesTable,
    outboxAttachmentsTable,
    inboxCardsTable,
    inboxReadStateTable,
    syncPositionTable,
    idxConversationsUpdatedAt,
    idxMessagesConversationOrder,
    idxActivityStepsMessageOrder,
    idxOutboxConversationCreated,
    idxOutboxStatusCreated,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'conversations',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('messages', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'messages',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('activity_steps', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'outbox_messages',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('outbox_attachments', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$ConversationsTableTableCreateCompanionBuilder =
    ConversationsTableCompanion Function({
      required String id,
      Value<String?> title,
      Value<String?> emoji,
      Value<int?> latestMessageId,
      Value<int?> lastReadMessageId,
      Value<int?> remoteReadMessageId,
      Value<String?> latestMessagePreview,
      required int createdAtMs,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$ConversationsTableTableUpdateCompanionBuilder =
    ConversationsTableCompanion Function({
      Value<String> id,
      Value<String?> title,
      Value<String?> emoji,
      Value<int?> latestMessageId,
      Value<int?> lastReadMessageId,
      Value<int?> remoteReadMessageId,
      Value<String?> latestMessagePreview,
      Value<int> createdAtMs,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

final class $$ConversationsTableTableReferences
    extends
        BaseReferences<
          _$ApolloDatabase,
          $ConversationsTableTable,
          ConversationRow
        > {
  $$ConversationsTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static MultiTypedResultKey<$MessagesTableTable, List<MessageRow>>
  _messagesTableRefsTable(_$ApolloDatabase db) => MultiTypedResultKey.fromTable(
    db.messagesTable,
    aliasName: 'conversations__id__messages__conversation_id',
  );

  $$MessagesTableTableProcessedTableManager get messagesTableRefs {
    final manager = $$MessagesTableTableTableManager(
      $_db,
      $_db.messagesTable,
    ).filter((f) => f.conversationId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_messagesTableRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ConversationsTableTableFilterComposer
    extends Composer<_$ApolloDatabase, $ConversationsTableTable> {
  $$ConversationsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get emoji => $composableBuilder(
    column: $table.emoji,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get latestMessageId => $composableBuilder(
    column: $table.latestMessageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastReadMessageId => $composableBuilder(
    column: $table.lastReadMessageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get remoteReadMessageId => $composableBuilder(
    column: $table.remoteReadMessageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get latestMessagePreview => $composableBuilder(
    column: $table.latestMessagePreview,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> messagesTableRefs(
    Expression<bool> Function($$MessagesTableTableFilterComposer f) f,
  ) {
    final $$MessagesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.conversationId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableFilterComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ConversationsTableTableOrderingComposer
    extends Composer<_$ApolloDatabase, $ConversationsTableTable> {
  $$ConversationsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get emoji => $composableBuilder(
    column: $table.emoji,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get latestMessageId => $composableBuilder(
    column: $table.latestMessageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastReadMessageId => $composableBuilder(
    column: $table.lastReadMessageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get remoteReadMessageId => $composableBuilder(
    column: $table.remoteReadMessageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get latestMessagePreview => $composableBuilder(
    column: $table.latestMessagePreview,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ConversationsTableTableAnnotationComposer
    extends Composer<_$ApolloDatabase, $ConversationsTableTable> {
  $$ConversationsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get emoji =>
      $composableBuilder(column: $table.emoji, builder: (column) => column);

  GeneratedColumn<int> get latestMessageId => $composableBuilder(
    column: $table.latestMessageId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastReadMessageId => $composableBuilder(
    column: $table.lastReadMessageId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get remoteReadMessageId => $composableBuilder(
    column: $table.remoteReadMessageId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get latestMessagePreview => $composableBuilder(
    column: $table.latestMessagePreview,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  Expression<T> messagesTableRefs<T extends Object>(
    Expression<T> Function($$MessagesTableTableAnnotationComposer a) f,
  ) {
    final $$MessagesTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.conversationId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableAnnotationComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ConversationsTableTableTableManager
    extends
        RootTableManager<
          _$ApolloDatabase,
          $ConversationsTableTable,
          ConversationRow,
          $$ConversationsTableTableFilterComposer,
          $$ConversationsTableTableOrderingComposer,
          $$ConversationsTableTableAnnotationComposer,
          $$ConversationsTableTableCreateCompanionBuilder,
          $$ConversationsTableTableUpdateCompanionBuilder,
          (ConversationRow, $$ConversationsTableTableReferences),
          ConversationRow,
          PrefetchHooks Function({bool messagesTableRefs})
        > {
  $$ConversationsTableTableTableManager(
    _$ApolloDatabase db,
    $ConversationsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ConversationsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ConversationsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ConversationsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<String?> emoji = const Value.absent(),
                Value<int?> latestMessageId = const Value.absent(),
                Value<int?> lastReadMessageId = const Value.absent(),
                Value<int?> remoteReadMessageId = const Value.absent(),
                Value<String?> latestMessagePreview = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ConversationsTableCompanion(
                id: id,
                title: title,
                emoji: emoji,
                latestMessageId: latestMessageId,
                lastReadMessageId: lastReadMessageId,
                remoteReadMessageId: remoteReadMessageId,
                latestMessagePreview: latestMessagePreview,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> title = const Value.absent(),
                Value<String?> emoji = const Value.absent(),
                Value<int?> latestMessageId = const Value.absent(),
                Value<int?> lastReadMessageId = const Value.absent(),
                Value<int?> remoteReadMessageId = const Value.absent(),
                Value<String?> latestMessagePreview = const Value.absent(),
                required int createdAtMs,
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => ConversationsTableCompanion.insert(
                id: id,
                title: title,
                emoji: emoji,
                latestMessageId: latestMessageId,
                lastReadMessageId: lastReadMessageId,
                remoteReadMessageId: remoteReadMessageId,
                latestMessagePreview: latestMessagePreview,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ConversationsTableTable, ConversationRow>(table),
                  $$ConversationsTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({messagesTableRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (messagesTableRefs) db.messagesTable,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (messagesTableRefs)
                    await $_getPrefetchedDataByColumns<
                      ConversationRow,
                      $ConversationsTableTable,
                      MessageRow,
                      $MessagesTableTable
                    >(
                      currentTable: table,
                      referencedTable: $$ConversationsTableTableReferences
                          ._messagesTableRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$ConversationsTableTableReferences(
                            db,
                            table,
                            p0,
                          ).messagesTableRefs,
                      currentColumn: 'id',
                      referencedColumn: 'conversation_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$ConversationsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$ApolloDatabase,
      $ConversationsTableTable,
      ConversationRow,
      $$ConversationsTableTableFilterComposer,
      $$ConversationsTableTableOrderingComposer,
      $$ConversationsTableTableAnnotationComposer,
      $$ConversationsTableTableCreateCompanionBuilder,
      $$ConversationsTableTableUpdateCompanionBuilder,
      (ConversationRow, $$ConversationsTableTableReferences),
      ConversationRow,
      PrefetchHooks Function({bool messagesTableRefs})
    >;
typedef $$MessagesTableTableCreateCompanionBuilder =
    MessagesTableCompanion Function({
      Value<int> localId,
      required String conversationId,
      Value<int?> serverMessageId,
      Value<String?> clientMessageId,
      required String role,
      required String content,
      Value<String?> attachmentsJson,
      Value<String?> spokenLinesJson,
      required int createdAtMs,
    });
typedef $$MessagesTableTableUpdateCompanionBuilder =
    MessagesTableCompanion Function({
      Value<int> localId,
      Value<String> conversationId,
      Value<int?> serverMessageId,
      Value<String?> clientMessageId,
      Value<String> role,
      Value<String> content,
      Value<String?> attachmentsJson,
      Value<String?> spokenLinesJson,
      Value<int> createdAtMs,
    });

final class $$MessagesTableTableReferences
    extends BaseReferences<_$ApolloDatabase, $MessagesTableTable, MessageRow> {
  $$MessagesTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ConversationsTableTable _conversationIdTable(_$ApolloDatabase db) =>
      db.conversationsTable.createAlias(
        'messages__conversation_id__conversations__id',
      );

  $$ConversationsTableTableProcessedTableManager get conversationId {
    final $_column = $_itemColumn<String>('conversation_id')!;

    final manager = $$ConversationsTableTableTableManager(
      $_db,
      $_db.conversationsTable,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_conversationIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$ActivityStepsTableTable, List<ActivityStepRow>>
  _activityStepsTableRefsTable(_$ApolloDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.activityStepsTable,
        aliasName: 'messages__local_id__activity_steps__message_local_id',
      );

  $$ActivityStepsTableTableProcessedTableManager get activityStepsTableRefs {
    final manager =
        $$ActivityStepsTableTableTableManager(
          $_db,
          $_db.activityStepsTable,
        ).filter(
          (f) => f.messageLocalId.localId.sqlEquals(
            $_itemColumn<int>('local_id')!,
          ),
        );

    final cache = $_typedResult.readTableOrNull(
      _activityStepsTableRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$MessagesTableTableFilterComposer
    extends Composer<_$ApolloDatabase, $MessagesTableTable> {
  $$MessagesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get localId => $composableBuilder(
    column: $table.localId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get serverMessageId => $composableBuilder(
    column: $table.serverMessageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientMessageId => $composableBuilder(
    column: $table.clientMessageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get attachmentsJson => $composableBuilder(
    column: $table.attachmentsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get spokenLinesJson => $composableBuilder(
    column: $table.spokenLinesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );

  $$ConversationsTableTableFilterComposer get conversationId {
    final $$ConversationsTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.conversationId,
      referencedTable: $db.conversationsTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ConversationsTableTableFilterComposer(
            $db: $db,
            $table: $db.conversationsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> activityStepsTableRefs(
    Expression<bool> Function($$ActivityStepsTableTableFilterComposer f) f,
  ) {
    final $$ActivityStepsTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.localId,
      referencedTable: $db.activityStepsTable,
      getReferencedColumn: (t) => t.messageLocalId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ActivityStepsTableTableFilterComposer(
            $db: $db,
            $table: $db.activityStepsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$MessagesTableTableOrderingComposer
    extends Composer<_$ApolloDatabase, $MessagesTableTable> {
  $$MessagesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get localId => $composableBuilder(
    column: $table.localId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get serverMessageId => $composableBuilder(
    column: $table.serverMessageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientMessageId => $composableBuilder(
    column: $table.clientMessageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get attachmentsJson => $composableBuilder(
    column: $table.attachmentsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get spokenLinesJson => $composableBuilder(
    column: $table.spokenLinesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$ConversationsTableTableOrderingComposer get conversationId {
    final $$ConversationsTableTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.conversationId,
      referencedTable: $db.conversationsTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ConversationsTableTableOrderingComposer(
            $db: $db,
            $table: $db.conversationsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$MessagesTableTableAnnotationComposer
    extends Composer<_$ApolloDatabase, $MessagesTableTable> {
  $$MessagesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get localId =>
      $composableBuilder(column: $table.localId, builder: (column) => column);

  GeneratedColumn<int> get serverMessageId => $composableBuilder(
    column: $table.serverMessageId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get clientMessageId => $composableBuilder(
    column: $table.clientMessageId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

  GeneratedColumn<String> get attachmentsJson => $composableBuilder(
    column: $table.attachmentsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get spokenLinesJson => $composableBuilder(
    column: $table.spokenLinesJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );

  $$ConversationsTableTableAnnotationComposer get conversationId {
    final $$ConversationsTableTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.conversationId,
          referencedTable: $db.conversationsTable,
          getReferencedColumn: (t) => t.id,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ConversationsTableTableAnnotationComposer(
                $db: $db,
                $table: $db.conversationsTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return composer;
  }

  Expression<T> activityStepsTableRefs<T extends Object>(
    Expression<T> Function($$ActivityStepsTableTableAnnotationComposer a) f,
  ) {
    final $$ActivityStepsTableTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.localId,
          referencedTable: $db.activityStepsTable,
          getReferencedColumn: (t) => t.messageLocalId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ActivityStepsTableTableAnnotationComposer(
                $db: $db,
                $table: $db.activityStepsTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$MessagesTableTableTableManager
    extends
        RootTableManager<
          _$ApolloDatabase,
          $MessagesTableTable,
          MessageRow,
          $$MessagesTableTableFilterComposer,
          $$MessagesTableTableOrderingComposer,
          $$MessagesTableTableAnnotationComposer,
          $$MessagesTableTableCreateCompanionBuilder,
          $$MessagesTableTableUpdateCompanionBuilder,
          (MessageRow, $$MessagesTableTableReferences),
          MessageRow,
          PrefetchHooks Function({
            bool conversationId,
            bool activityStepsTableRefs,
          })
        > {
  $$MessagesTableTableTableManager(
    _$ApolloDatabase db,
    $MessagesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MessagesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MessagesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MessagesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> localId = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<int?> serverMessageId = const Value.absent(),
                Value<String?> clientMessageId = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<String?> attachmentsJson = const Value.absent(),
                Value<String?> spokenLinesJson = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
              }) => MessagesTableCompanion(
                localId: localId,
                conversationId: conversationId,
                serverMessageId: serverMessageId,
                clientMessageId: clientMessageId,
                role: role,
                content: content,
                attachmentsJson: attachmentsJson,
                spokenLinesJson: spokenLinesJson,
                createdAtMs: createdAtMs,
              ),
          createCompanionCallback:
              ({
                Value<int> localId = const Value.absent(),
                required String conversationId,
                Value<int?> serverMessageId = const Value.absent(),
                Value<String?> clientMessageId = const Value.absent(),
                required String role,
                required String content,
                Value<String?> attachmentsJson = const Value.absent(),
                Value<String?> spokenLinesJson = const Value.absent(),
                required int createdAtMs,
              }) => MessagesTableCompanion.insert(
                localId: localId,
                conversationId: conversationId,
                serverMessageId: serverMessageId,
                clientMessageId: clientMessageId,
                role: role,
                content: content,
                attachmentsJson: attachmentsJson,
                spokenLinesJson: spokenLinesJson,
                createdAtMs: createdAtMs,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MessagesTableTable, MessageRow>(table),
                  $$MessagesTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({conversationId = false, activityStepsTableRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (activityStepsTableRefs) db.activityStepsTable,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (conversationId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.conversationId,
                            referencedTable: $$MessagesTableTableReferences
                                ._conversationIdTable(db),
                            referencedColumn: $$MessagesTableTableReferences
                                ._conversationIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (activityStepsTableRefs)
                        await $_getPrefetchedDataByColumns<
                          MessageRow,
                          $MessagesTableTable,
                          ActivityStepRow,
                          $ActivityStepsTableTable
                        >(
                          currentTable: table,
                          referencedTable: $$MessagesTableTableReferences
                              ._activityStepsTableRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$MessagesTableTableReferences(
                                db,
                                table,
                                p0,
                              ).activityStepsTableRefs,
                          currentColumn: 'local_id',
                          referencedColumn: 'message_local_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$MessagesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$ApolloDatabase,
      $MessagesTableTable,
      MessageRow,
      $$MessagesTableTableFilterComposer,
      $$MessagesTableTableOrderingComposer,
      $$MessagesTableTableAnnotationComposer,
      $$MessagesTableTableCreateCompanionBuilder,
      $$MessagesTableTableUpdateCompanionBuilder,
      (MessageRow, $$MessagesTableTableReferences),
      MessageRow,
      PrefetchHooks Function({bool conversationId, bool activityStepsTableRefs})
    >;
typedef $$ActivityStepsTableTableCreateCompanionBuilder =
    ActivityStepsTableCompanion Function({
      Value<int> localId,
      required int messageLocalId,
      required int stepOrder,
      required String stepId,
      required String kind,
      required String status,
      required int timestampMs,
      Value<int?> durationMs,
      Value<String?> textContent,
      Value<String?> toolName,
      Value<String?> arguments,
      Value<String?> result,
      Value<String?> error,
    });
typedef $$ActivityStepsTableTableUpdateCompanionBuilder =
    ActivityStepsTableCompanion Function({
      Value<int> localId,
      Value<int> messageLocalId,
      Value<int> stepOrder,
      Value<String> stepId,
      Value<String> kind,
      Value<String> status,
      Value<int> timestampMs,
      Value<int?> durationMs,
      Value<String?> textContent,
      Value<String?> toolName,
      Value<String?> arguments,
      Value<String?> result,
      Value<String?> error,
    });

final class $$ActivityStepsTableTableReferences
    extends
        BaseReferences<
          _$ApolloDatabase,
          $ActivityStepsTableTable,
          ActivityStepRow
        > {
  $$ActivityStepsTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $MessagesTableTable _messageLocalIdTable(_$ApolloDatabase db) => db
      .messagesTable
      .createAlias('activity_steps__message_local_id__messages__local_id');

  $$MessagesTableTableProcessedTableManager get messageLocalId {
    final $_column = $_itemColumn<int>('message_local_id')!;

    final manager = $$MessagesTableTableTableManager(
      $_db,
      $_db.messagesTable,
    ).filter((f) => f.localId.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_messageLocalIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ActivityStepsTableTableFilterComposer
    extends Composer<_$ApolloDatabase, $ActivityStepsTableTable> {
  $$ActivityStepsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get localId => $composableBuilder(
    column: $table.localId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get stepOrder => $composableBuilder(
    column: $table.stepOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stepId => $composableBuilder(
    column: $table.stepId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get timestampMs => $composableBuilder(
    column: $table.timestampMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get textContent => $composableBuilder(
    column: $table.textContent,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toolName => $composableBuilder(
    column: $table.toolName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get arguments => $composableBuilder(
    column: $table.arguments,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get result => $composableBuilder(
    column: $table.result,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get error => $composableBuilder(
    column: $table.error,
    builder: (column) => ColumnFilters(column),
  );

  $$MessagesTableTableFilterComposer get messageLocalId {
    final $$MessagesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.messageLocalId,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.localId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableFilterComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ActivityStepsTableTableOrderingComposer
    extends Composer<_$ApolloDatabase, $ActivityStepsTableTable> {
  $$ActivityStepsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get localId => $composableBuilder(
    column: $table.localId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get stepOrder => $composableBuilder(
    column: $table.stepOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stepId => $composableBuilder(
    column: $table.stepId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get timestampMs => $composableBuilder(
    column: $table.timestampMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get textContent => $composableBuilder(
    column: $table.textContent,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toolName => $composableBuilder(
    column: $table.toolName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get arguments => $composableBuilder(
    column: $table.arguments,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get result => $composableBuilder(
    column: $table.result,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get error => $composableBuilder(
    column: $table.error,
    builder: (column) => ColumnOrderings(column),
  );

  $$MessagesTableTableOrderingComposer get messageLocalId {
    final $$MessagesTableTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.messageLocalId,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.localId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableOrderingComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ActivityStepsTableTableAnnotationComposer
    extends Composer<_$ApolloDatabase, $ActivityStepsTableTable> {
  $$ActivityStepsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get localId =>
      $composableBuilder(column: $table.localId, builder: (column) => column);

  GeneratedColumn<int> get stepOrder =>
      $composableBuilder(column: $table.stepOrder, builder: (column) => column);

  GeneratedColumn<String> get stepId =>
      $composableBuilder(column: $table.stepId, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get timestampMs => $composableBuilder(
    column: $table.timestampMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get textContent => $composableBuilder(
    column: $table.textContent,
    builder: (column) => column,
  );

  GeneratedColumn<String> get toolName =>
      $composableBuilder(column: $table.toolName, builder: (column) => column);

  GeneratedColumn<String> get arguments =>
      $composableBuilder(column: $table.arguments, builder: (column) => column);

  GeneratedColumn<String> get result =>
      $composableBuilder(column: $table.result, builder: (column) => column);

  GeneratedColumn<String> get error =>
      $composableBuilder(column: $table.error, builder: (column) => column);

  $$MessagesTableTableAnnotationComposer get messageLocalId {
    final $$MessagesTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.messageLocalId,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.localId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableAnnotationComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ActivityStepsTableTableTableManager
    extends
        RootTableManager<
          _$ApolloDatabase,
          $ActivityStepsTableTable,
          ActivityStepRow,
          $$ActivityStepsTableTableFilterComposer,
          $$ActivityStepsTableTableOrderingComposer,
          $$ActivityStepsTableTableAnnotationComposer,
          $$ActivityStepsTableTableCreateCompanionBuilder,
          $$ActivityStepsTableTableUpdateCompanionBuilder,
          (ActivityStepRow, $$ActivityStepsTableTableReferences),
          ActivityStepRow,
          PrefetchHooks Function({bool messageLocalId})
        > {
  $$ActivityStepsTableTableTableManager(
    _$ApolloDatabase db,
    $ActivityStepsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ActivityStepsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ActivityStepsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ActivityStepsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> localId = const Value.absent(),
                Value<int> messageLocalId = const Value.absent(),
                Value<int> stepOrder = const Value.absent(),
                Value<String> stepId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> timestampMs = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                Value<String?> textContent = const Value.absent(),
                Value<String?> toolName = const Value.absent(),
                Value<String?> arguments = const Value.absent(),
                Value<String?> result = const Value.absent(),
                Value<String?> error = const Value.absent(),
              }) => ActivityStepsTableCompanion(
                localId: localId,
                messageLocalId: messageLocalId,
                stepOrder: stepOrder,
                stepId: stepId,
                kind: kind,
                status: status,
                timestampMs: timestampMs,
                durationMs: durationMs,
                textContent: textContent,
                toolName: toolName,
                arguments: arguments,
                result: result,
                error: error,
              ),
          createCompanionCallback:
              ({
                Value<int> localId = const Value.absent(),
                required int messageLocalId,
                required int stepOrder,
                required String stepId,
                required String kind,
                required String status,
                required int timestampMs,
                Value<int?> durationMs = const Value.absent(),
                Value<String?> textContent = const Value.absent(),
                Value<String?> toolName = const Value.absent(),
                Value<String?> arguments = const Value.absent(),
                Value<String?> result = const Value.absent(),
                Value<String?> error = const Value.absent(),
              }) => ActivityStepsTableCompanion.insert(
                localId: localId,
                messageLocalId: messageLocalId,
                stepOrder: stepOrder,
                stepId: stepId,
                kind: kind,
                status: status,
                timestampMs: timestampMs,
                durationMs: durationMs,
                textContent: textContent,
                toolName: toolName,
                arguments: arguments,
                result: result,
                error: error,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ActivityStepsTableTable, ActivityStepRow>(table),
                  $$ActivityStepsTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({messageLocalId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (messageLocalId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.messageLocalId,
                        referencedTable: $$ActivityStepsTableTableReferences
                            ._messageLocalIdTable(db),
                        referencedColumn: $$ActivityStepsTableTableReferences
                            ._messageLocalIdTable(db)
                            .localId,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ActivityStepsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$ApolloDatabase,
      $ActivityStepsTableTable,
      ActivityStepRow,
      $$ActivityStepsTableTableFilterComposer,
      $$ActivityStepsTableTableOrderingComposer,
      $$ActivityStepsTableTableAnnotationComposer,
      $$ActivityStepsTableTableCreateCompanionBuilder,
      $$ActivityStepsTableTableUpdateCompanionBuilder,
      (ActivityStepRow, $$ActivityStepsTableTableReferences),
      ActivityStepRow,
      PrefetchHooks Function({bool messageLocalId})
    >;
typedef $$OutboxMessagesTableTableCreateCompanionBuilder =
    OutboxMessagesTableCompanion Function({
      required String clientMessageId,
      required String conversationId,
      Value<int?> inboxCardId,
      required bool canShowScreen,
      required bool canControlPhone,
      required bool fromLive,
      Value<String?> callContextJson,
      Value<String?> spokenLinesJson,
      required String content,
      required bool hasAttachments,
      required String status,
      Value<String?> errorMessage,
      required int attemptCount,
      required int createdAtMs,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$OutboxMessagesTableTableUpdateCompanionBuilder =
    OutboxMessagesTableCompanion Function({
      Value<String> clientMessageId,
      Value<String> conversationId,
      Value<int?> inboxCardId,
      Value<bool> canShowScreen,
      Value<bool> canControlPhone,
      Value<bool> fromLive,
      Value<String?> callContextJson,
      Value<String?> spokenLinesJson,
      Value<String> content,
      Value<bool> hasAttachments,
      Value<String> status,
      Value<String?> errorMessage,
      Value<int> attemptCount,
      Value<int> createdAtMs,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

final class $$OutboxMessagesTableTableReferences
    extends
        BaseReferences<
          _$ApolloDatabase,
          $OutboxMessagesTableTable,
          OutboxMessageRow
        > {
  $$OutboxMessagesTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static MultiTypedResultKey<
    $OutboxAttachmentsTableTable,
    List<OutboxAttachmentRow>
  >
  _outboxAttachmentsTableRefsTable(_$ApolloDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.outboxAttachmentsTable,
        aliasName: 'outbox_messages__client_message_id__outbox_attachments__client_message_id',
      );

  $$OutboxAttachmentsTableTableProcessedTableManager
  get outboxAttachmentsTableRefs {
    final manager =
        $$OutboxAttachmentsTableTableTableManager(
          $_db,
          $_db.outboxAttachmentsTable,
        ).filter(
          (f) => f.clientMessageId.clientMessageId.sqlEquals(
            $_itemColumn<String>('client_message_id')!,
          ),
        );

    final cache = $_typedResult.readTableOrNull(
      _outboxAttachmentsTableRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$OutboxMessagesTableTableFilterComposer
    extends Composer<_$ApolloDatabase, $OutboxMessagesTableTable> {
  $$OutboxMessagesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get clientMessageId => $composableBuilder(
    column: $table.clientMessageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get inboxCardId => $composableBuilder(
    column: $table.inboxCardId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get canShowScreen => $composableBuilder(
    column: $table.canShowScreen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get canControlPhone => $composableBuilder(
    column: $table.canControlPhone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get fromLive => $composableBuilder(
    column: $table.fromLive,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get callContextJson => $composableBuilder(
    column: $table.callContextJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get spokenLinesJson => $composableBuilder(
    column: $table.spokenLinesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasAttachments => $composableBuilder(
    column: $table.hasAttachments,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get attemptCount => $composableBuilder(
    column: $table.attemptCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> outboxAttachmentsTableRefs(
    Expression<bool> Function($$OutboxAttachmentsTableTableFilterComposer f) f,
  ) {
    final $$OutboxAttachmentsTableTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.clientMessageId,
          referencedTable: $db.outboxAttachmentsTable,
          getReferencedColumn: (t) => t.clientMessageId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$OutboxAttachmentsTableTableFilterComposer(
                $db: $db,
                $table: $db.outboxAttachmentsTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$OutboxMessagesTableTableOrderingComposer
    extends Composer<_$ApolloDatabase, $OutboxMessagesTableTable> {
  $$OutboxMessagesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get clientMessageId => $composableBuilder(
    column: $table.clientMessageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get inboxCardId => $composableBuilder(
    column: $table.inboxCardId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get canShowScreen => $composableBuilder(
    column: $table.canShowScreen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get canControlPhone => $composableBuilder(
    column: $table.canControlPhone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get fromLive => $composableBuilder(
    column: $table.fromLive,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get callContextJson => $composableBuilder(
    column: $table.callContextJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get spokenLinesJson => $composableBuilder(
    column: $table.spokenLinesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasAttachments => $composableBuilder(
    column: $table.hasAttachments,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attemptCount => $composableBuilder(
    column: $table.attemptCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxMessagesTableTableAnnotationComposer
    extends Composer<_$ApolloDatabase, $OutboxMessagesTableTable> {
  $$OutboxMessagesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get clientMessageId => $composableBuilder(
    column: $table.clientMessageId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get inboxCardId => $composableBuilder(
    column: $table.inboxCardId,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get canShowScreen => $composableBuilder(
    column: $table.canShowScreen,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get canControlPhone => $composableBuilder(
    column: $table.canControlPhone,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get fromLive =>
      $composableBuilder(column: $table.fromLive, builder: (column) => column);

  GeneratedColumn<String> get callContextJson => $composableBuilder(
    column: $table.callContextJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get spokenLinesJson => $composableBuilder(
    column: $table.spokenLinesJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

  GeneratedColumn<bool> get hasAttachments => $composableBuilder(
    column: $table.hasAttachments,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => column,
  );

  GeneratedColumn<int> get attemptCount => $composableBuilder(
    column: $table.attemptCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  Expression<T> outboxAttachmentsTableRefs<T extends Object>(
    Expression<T> Function($$OutboxAttachmentsTableTableAnnotationComposer a) f,
  ) {
    final $$OutboxAttachmentsTableTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.clientMessageId,
          referencedTable: $db.outboxAttachmentsTable,
          getReferencedColumn: (t) => t.clientMessageId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$OutboxAttachmentsTableTableAnnotationComposer(
                $db: $db,
                $table: $db.outboxAttachmentsTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$OutboxMessagesTableTableTableManager
    extends
        RootTableManager<
          _$ApolloDatabase,
          $OutboxMessagesTableTable,
          OutboxMessageRow,
          $$OutboxMessagesTableTableFilterComposer,
          $$OutboxMessagesTableTableOrderingComposer,
          $$OutboxMessagesTableTableAnnotationComposer,
          $$OutboxMessagesTableTableCreateCompanionBuilder,
          $$OutboxMessagesTableTableUpdateCompanionBuilder,
          (OutboxMessageRow, $$OutboxMessagesTableTableReferences),
          OutboxMessageRow,
          PrefetchHooks Function({bool outboxAttachmentsTableRefs})
        > {
  $$OutboxMessagesTableTableTableManager(
    _$ApolloDatabase db,
    $OutboxMessagesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxMessagesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxMessagesTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$OutboxMessagesTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> clientMessageId = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<int?> inboxCardId = const Value.absent(),
                Value<bool> canShowScreen = const Value.absent(),
                Value<bool> canControlPhone = const Value.absent(),
                Value<bool> fromLive = const Value.absent(),
                Value<String?> callContextJson = const Value.absent(),
                Value<String?> spokenLinesJson = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<bool> hasAttachments = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int> attemptCount = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxMessagesTableCompanion(
                clientMessageId: clientMessageId,
                conversationId: conversationId,
                inboxCardId: inboxCardId,
                canShowScreen: canShowScreen,
                canControlPhone: canControlPhone,
                fromLive: fromLive,
                callContextJson: callContextJson,
                spokenLinesJson: spokenLinesJson,
                content: content,
                hasAttachments: hasAttachments,
                status: status,
                errorMessage: errorMessage,
                attemptCount: attemptCount,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String clientMessageId,
                required String conversationId,
                Value<int?> inboxCardId = const Value.absent(),
                required bool canShowScreen,
                required bool canControlPhone,
                required bool fromLive,
                Value<String?> callContextJson = const Value.absent(),
                Value<String?> spokenLinesJson = const Value.absent(),
                required String content,
                required bool hasAttachments,
                required String status,
                Value<String?> errorMessage = const Value.absent(),
                required int attemptCount,
                required int createdAtMs,
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => OutboxMessagesTableCompanion.insert(
                clientMessageId: clientMessageId,
                conversationId: conversationId,
                inboxCardId: inboxCardId,
                canShowScreen: canShowScreen,
                canControlPhone: canControlPhone,
                fromLive: fromLive,
                callContextJson: callContextJson,
                spokenLinesJson: spokenLinesJson,
                content: content,
                hasAttachments: hasAttachments,
                status: status,
                errorMessage: errorMessage,
                attemptCount: attemptCount,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxMessagesTableTable, OutboxMessageRow>(
                    table,
                  ),
                  $$OutboxMessagesTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({outboxAttachmentsTableRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (outboxAttachmentsTableRefs) db.outboxAttachmentsTable,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (outboxAttachmentsTableRefs)
                    await $_getPrefetchedDataByColumns<
                      OutboxMessageRow,
                      $OutboxMessagesTableTable,
                      OutboxAttachmentRow,
                      $OutboxAttachmentsTableTable
                    >(
                      currentTable: table,
                      referencedTable: $$OutboxMessagesTableTableReferences
                          ._outboxAttachmentsTableRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$OutboxMessagesTableTableReferences(
                            db,
                            table,
                            p0,
                          ).outboxAttachmentsTableRefs,
                      currentColumn: 'client_message_id',
                      referencedColumn: 'client_message_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$OutboxMessagesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$ApolloDatabase,
      $OutboxMessagesTableTable,
      OutboxMessageRow,
      $$OutboxMessagesTableTableFilterComposer,
      $$OutboxMessagesTableTableOrderingComposer,
      $$OutboxMessagesTableTableAnnotationComposer,
      $$OutboxMessagesTableTableCreateCompanionBuilder,
      $$OutboxMessagesTableTableUpdateCompanionBuilder,
      (OutboxMessageRow, $$OutboxMessagesTableTableReferences),
      OutboxMessageRow,
      PrefetchHooks Function({bool outboxAttachmentsTableRefs})
    >;
typedef $$OutboxAttachmentsTableTableCreateCompanionBuilder =
    OutboxAttachmentsTableCompanion Function({
      required String clientMessageId,
      required int position,
      required String name,
      required String mimeType,
      required bool inlineImage,
      required Uint8List bytes,
      Value<int> rowid,
    });
typedef $$OutboxAttachmentsTableTableUpdateCompanionBuilder =
    OutboxAttachmentsTableCompanion Function({
      Value<String> clientMessageId,
      Value<int> position,
      Value<String> name,
      Value<String> mimeType,
      Value<bool> inlineImage,
      Value<Uint8List> bytes,
      Value<int> rowid,
    });

final class $$OutboxAttachmentsTableTableReferences
    extends
        BaseReferences<
          _$ApolloDatabase,
          $OutboxAttachmentsTableTable,
          OutboxAttachmentRow
        > {
  $$OutboxAttachmentsTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $OutboxMessagesTableTable _clientMessageIdTable(
    _$ApolloDatabase db,
  ) => db.outboxMessagesTable.createAlias(
    'outbox_attachments__client_message_id__outbox_messages__client_message_id',
  );

  $$OutboxMessagesTableTableProcessedTableManager get clientMessageId {
    final $_column = $_itemColumn<String>('client_message_id')!;

    final manager = $$OutboxMessagesTableTableTableManager(
      $_db,
      $_db.outboxMessagesTable,
    ).filter((f) => f.clientMessageId.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_clientMessageIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$OutboxAttachmentsTableTableFilterComposer
    extends Composer<_$ApolloDatabase, $OutboxAttachmentsTableTable> {
  $$OutboxAttachmentsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get inlineImage => $composableBuilder(
    column: $table.inlineImage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get bytes => $composableBuilder(
    column: $table.bytes,
    builder: (column) => ColumnFilters(column),
  );

  $$OutboxMessagesTableTableFilterComposer get clientMessageId {
    final $$OutboxMessagesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.clientMessageId,
      referencedTable: $db.outboxMessagesTable,
      getReferencedColumn: (t) => t.clientMessageId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$OutboxMessagesTableTableFilterComposer(
            $db: $db,
            $table: $db.outboxMessagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$OutboxAttachmentsTableTableOrderingComposer
    extends Composer<_$ApolloDatabase, $OutboxAttachmentsTableTable> {
  $$OutboxAttachmentsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get inlineImage => $composableBuilder(
    column: $table.inlineImage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get bytes => $composableBuilder(
    column: $table.bytes,
    builder: (column) => ColumnOrderings(column),
  );

  $$OutboxMessagesTableTableOrderingComposer get clientMessageId {
    final $$OutboxMessagesTableTableOrderingComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.clientMessageId,
          referencedTable: $db.outboxMessagesTable,
          getReferencedColumn: (t) => t.clientMessageId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$OutboxMessagesTableTableOrderingComposer(
                $db: $db,
                $table: $db.outboxMessagesTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return composer;
  }
}

class $$OutboxAttachmentsTableTableAnnotationComposer
    extends Composer<_$ApolloDatabase, $OutboxAttachmentsTableTable> {
  $$OutboxAttachmentsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<bool> get inlineImage => $composableBuilder(
    column: $table.inlineImage,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get bytes =>
      $composableBuilder(column: $table.bytes, builder: (column) => column);

  $$OutboxMessagesTableTableAnnotationComposer get clientMessageId {
    final $$OutboxMessagesTableTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.clientMessageId,
          referencedTable: $db.outboxMessagesTable,
          getReferencedColumn: (t) => t.clientMessageId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$OutboxMessagesTableTableAnnotationComposer(
                $db: $db,
                $table: $db.outboxMessagesTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return composer;
  }
}

class $$OutboxAttachmentsTableTableTableManager
    extends
        RootTableManager<
          _$ApolloDatabase,
          $OutboxAttachmentsTableTable,
          OutboxAttachmentRow,
          $$OutboxAttachmentsTableTableFilterComposer,
          $$OutboxAttachmentsTableTableOrderingComposer,
          $$OutboxAttachmentsTableTableAnnotationComposer,
          $$OutboxAttachmentsTableTableCreateCompanionBuilder,
          $$OutboxAttachmentsTableTableUpdateCompanionBuilder,
          (OutboxAttachmentRow, $$OutboxAttachmentsTableTableReferences),
          OutboxAttachmentRow,
          PrefetchHooks Function({bool clientMessageId})
        > {
  $$OutboxAttachmentsTableTableTableManager(
    _$ApolloDatabase db,
    $OutboxAttachmentsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxAttachmentsTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$OutboxAttachmentsTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$OutboxAttachmentsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> clientMessageId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<bool> inlineImage = const Value.absent(),
                Value<Uint8List> bytes = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxAttachmentsTableCompanion(
                clientMessageId: clientMessageId,
                position: position,
                name: name,
                mimeType: mimeType,
                inlineImage: inlineImage,
                bytes: bytes,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String clientMessageId,
                required int position,
                required String name,
                required String mimeType,
                required bool inlineImage,
                required Uint8List bytes,
                Value<int> rowid = const Value.absent(),
              }) => OutboxAttachmentsTableCompanion.insert(
                clientMessageId: clientMessageId,
                position: position,
                name: name,
                mimeType: mimeType,
                inlineImage: inlineImage,
                bytes: bytes,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $OutboxAttachmentsTableTable,
                    OutboxAttachmentRow
                  >(table),
                  $$OutboxAttachmentsTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({clientMessageId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (clientMessageId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.clientMessageId,
                        referencedTable: $$OutboxAttachmentsTableTableReferences
                            ._clientMessageIdTable(db),
                        referencedColumn:
                            $$OutboxAttachmentsTableTableReferences
                                ._clientMessageIdTable(db)
                                .clientMessageId,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$OutboxAttachmentsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$ApolloDatabase,
      $OutboxAttachmentsTableTable,
      OutboxAttachmentRow,
      $$OutboxAttachmentsTableTableFilterComposer,
      $$OutboxAttachmentsTableTableOrderingComposer,
      $$OutboxAttachmentsTableTableAnnotationComposer,
      $$OutboxAttachmentsTableTableCreateCompanionBuilder,
      $$OutboxAttachmentsTableTableUpdateCompanionBuilder,
      (OutboxAttachmentRow, $$OutboxAttachmentsTableTableReferences),
      OutboxAttachmentRow,
      PrefetchHooks Function({bool clientMessageId})
    >;
typedef $$InboxCardsTableTableCreateCompanionBuilder =
    InboxCardsTableCompanion Function({
      Value<int> cardId,
      Value<String?> title,
      required String content,
      required int createdAtMs,
      required bool isRead,
      Value<String?> conversationId,
    });
typedef $$InboxCardsTableTableUpdateCompanionBuilder =
    InboxCardsTableCompanion Function({
      Value<int> cardId,
      Value<String?> title,
      Value<String> content,
      Value<int> createdAtMs,
      Value<bool> isRead,
      Value<String?> conversationId,
    });

class $$InboxCardsTableTableFilterComposer
    extends Composer<_$ApolloDatabase, $InboxCardsTableTable> {
  $$InboxCardsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get cardId => $composableBuilder(
    column: $table.cardId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isRead => $composableBuilder(
    column: $table.isRead,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$InboxCardsTableTableOrderingComposer
    extends Composer<_$ApolloDatabase, $InboxCardsTableTable> {
  $$InboxCardsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get cardId => $composableBuilder(
    column: $table.cardId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isRead => $composableBuilder(
    column: $table.isRead,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$InboxCardsTableTableAnnotationComposer
    extends Composer<_$ApolloDatabase, $InboxCardsTableTable> {
  $$InboxCardsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get cardId =>
      $composableBuilder(column: $table.cardId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isRead =>
      $composableBuilder(column: $table.isRead, builder: (column) => column);

  GeneratedColumn<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => column,
  );
}

class $$InboxCardsTableTableTableManager
    extends
        RootTableManager<
          _$ApolloDatabase,
          $InboxCardsTableTable,
          InboxCardRow,
          $$InboxCardsTableTableFilterComposer,
          $$InboxCardsTableTableOrderingComposer,
          $$InboxCardsTableTableAnnotationComposer,
          $$InboxCardsTableTableCreateCompanionBuilder,
          $$InboxCardsTableTableUpdateCompanionBuilder,
          (
            InboxCardRow,
            BaseReferences<
              _$ApolloDatabase,
              $InboxCardsTableTable,
              InboxCardRow
            >,
          ),
          InboxCardRow,
          PrefetchHooks Function()
        > {
  $$InboxCardsTableTableTableManager(
    _$ApolloDatabase db,
    $InboxCardsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$InboxCardsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$InboxCardsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$InboxCardsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> cardId = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<bool> isRead = const Value.absent(),
                Value<String?> conversationId = const Value.absent(),
              }) => InboxCardsTableCompanion(
                cardId: cardId,
                title: title,
                content: content,
                createdAtMs: createdAtMs,
                isRead: isRead,
                conversationId: conversationId,
              ),
          createCompanionCallback:
              ({
                Value<int> cardId = const Value.absent(),
                Value<String?> title = const Value.absent(),
                required String content,
                required int createdAtMs,
                required bool isRead,
                Value<String?> conversationId = const Value.absent(),
              }) => InboxCardsTableCompanion.insert(
                cardId: cardId,
                title: title,
                content: content,
                createdAtMs: createdAtMs,
                isRead: isRead,
                conversationId: conversationId,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$InboxCardsTableTable, InboxCardRow>(table),
                  BaseReferences<
                    _$ApolloDatabase,
                    $InboxCardsTableTable,
                    InboxCardRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$InboxCardsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$ApolloDatabase,
      $InboxCardsTableTable,
      InboxCardRow,
      $$InboxCardsTableTableFilterComposer,
      $$InboxCardsTableTableOrderingComposer,
      $$InboxCardsTableTableAnnotationComposer,
      $$InboxCardsTableTableCreateCompanionBuilder,
      $$InboxCardsTableTableUpdateCompanionBuilder,
      (
        InboxCardRow,
        BaseReferences<_$ApolloDatabase, $InboxCardsTableTable, InboxCardRow>,
      ),
      InboxCardRow,
      PrefetchHooks Function()
    >;
typedef $$InboxReadStateTableTableCreateCompanionBuilder =
    InboxReadStateTableCompanion Function({
      Value<int> id,
      required int throughId,
      required bool pending,
    });
typedef $$InboxReadStateTableTableUpdateCompanionBuilder =
    InboxReadStateTableCompanion Function({
      Value<int> id,
      Value<int> throughId,
      Value<bool> pending,
    });

class $$InboxReadStateTableTableFilterComposer
    extends Composer<_$ApolloDatabase, $InboxReadStateTableTable> {
  $$InboxReadStateTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get throughId => $composableBuilder(
    column: $table.throughId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get pending => $composableBuilder(
    column: $table.pending,
    builder: (column) => ColumnFilters(column),
  );
}

class $$InboxReadStateTableTableOrderingComposer
    extends Composer<_$ApolloDatabase, $InboxReadStateTableTable> {
  $$InboxReadStateTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get throughId => $composableBuilder(
    column: $table.throughId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get pending => $composableBuilder(
    column: $table.pending,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$InboxReadStateTableTableAnnotationComposer
    extends Composer<_$ApolloDatabase, $InboxReadStateTableTable> {
  $$InboxReadStateTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get throughId =>
      $composableBuilder(column: $table.throughId, builder: (column) => column);

  GeneratedColumn<bool> get pending =>
      $composableBuilder(column: $table.pending, builder: (column) => column);
}

class $$InboxReadStateTableTableTableManager
    extends
        RootTableManager<
          _$ApolloDatabase,
          $InboxReadStateTableTable,
          InboxReadStateRow,
          $$InboxReadStateTableTableFilterComposer,
          $$InboxReadStateTableTableOrderingComposer,
          $$InboxReadStateTableTableAnnotationComposer,
          $$InboxReadStateTableTableCreateCompanionBuilder,
          $$InboxReadStateTableTableUpdateCompanionBuilder,
          (
            InboxReadStateRow,
            BaseReferences<
              _$ApolloDatabase,
              $InboxReadStateTableTable,
              InboxReadStateRow
            >,
          ),
          InboxReadStateRow,
          PrefetchHooks Function()
        > {
  $$InboxReadStateTableTableTableManager(
    _$ApolloDatabase db,
    $InboxReadStateTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$InboxReadStateTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$InboxReadStateTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$InboxReadStateTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> throughId = const Value.absent(),
                Value<bool> pending = const Value.absent(),
              }) => InboxReadStateTableCompanion(
                id: id,
                throughId: throughId,
                pending: pending,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int throughId,
                required bool pending,
              }) => InboxReadStateTableCompanion.insert(
                id: id,
                throughId: throughId,
                pending: pending,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$InboxReadStateTableTable, InboxReadStateRow>(
                    table,
                  ),
                  BaseReferences<
                    _$ApolloDatabase,
                    $InboxReadStateTableTable,
                    InboxReadStateRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$InboxReadStateTableTableProcessedTableManager =
    ProcessedTableManager<
      _$ApolloDatabase,
      $InboxReadStateTableTable,
      InboxReadStateRow,
      $$InboxReadStateTableTableFilterComposer,
      $$InboxReadStateTableTableOrderingComposer,
      $$InboxReadStateTableTableAnnotationComposer,
      $$InboxReadStateTableTableCreateCompanionBuilder,
      $$InboxReadStateTableTableUpdateCompanionBuilder,
      (
        InboxReadStateRow,
        BaseReferences<
          _$ApolloDatabase,
          $InboxReadStateTableTable,
          InboxReadStateRow
        >,
      ),
      InboxReadStateRow,
      PrefetchHooks Function()
    >;
typedef $$SyncPositionTableTableCreateCompanionBuilder =
    SyncPositionTableCompanion Function({
      Value<int> id,
      Value<String?> conversationCursor,
      Value<int> inboxRevision,
    });
typedef $$SyncPositionTableTableUpdateCompanionBuilder =
    SyncPositionTableCompanion Function({
      Value<int> id,
      Value<String?> conversationCursor,
      Value<int> inboxRevision,
    });

class $$SyncPositionTableTableFilterComposer
    extends Composer<_$ApolloDatabase, $SyncPositionTableTable> {
  $$SyncPositionTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conversationCursor => $composableBuilder(
    column: $table.conversationCursor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get inboxRevision => $composableBuilder(
    column: $table.inboxRevision,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncPositionTableTableOrderingComposer
    extends Composer<_$ApolloDatabase, $SyncPositionTableTable> {
  $$SyncPositionTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conversationCursor => $composableBuilder(
    column: $table.conversationCursor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get inboxRevision => $composableBuilder(
    column: $table.inboxRevision,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncPositionTableTableAnnotationComposer
    extends Composer<_$ApolloDatabase, $SyncPositionTableTable> {
  $$SyncPositionTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get conversationCursor => $composableBuilder(
    column: $table.conversationCursor,
    builder: (column) => column,
  );

  GeneratedColumn<int> get inboxRevision => $composableBuilder(
    column: $table.inboxRevision,
    builder: (column) => column,
  );
}

class $$SyncPositionTableTableTableManager
    extends
        RootTableManager<
          _$ApolloDatabase,
          $SyncPositionTableTable,
          SyncPositionRow,
          $$SyncPositionTableTableFilterComposer,
          $$SyncPositionTableTableOrderingComposer,
          $$SyncPositionTableTableAnnotationComposer,
          $$SyncPositionTableTableCreateCompanionBuilder,
          $$SyncPositionTableTableUpdateCompanionBuilder,
          (
            SyncPositionRow,
            BaseReferences<
              _$ApolloDatabase,
              $SyncPositionTableTable,
              SyncPositionRow
            >,
          ),
          SyncPositionRow,
          PrefetchHooks Function()
        > {
  $$SyncPositionTableTableTableManager(
    _$ApolloDatabase db,
    $SyncPositionTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncPositionTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncPositionTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncPositionTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> conversationCursor = const Value.absent(),
                Value<int> inboxRevision = const Value.absent(),
              }) => SyncPositionTableCompanion(
                id: id,
                conversationCursor: conversationCursor,
                inboxRevision: inboxRevision,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> conversationCursor = const Value.absent(),
                Value<int> inboxRevision = const Value.absent(),
              }) => SyncPositionTableCompanion.insert(
                id: id,
                conversationCursor: conversationCursor,
                inboxRevision: inboxRevision,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncPositionTableTable, SyncPositionRow>(table),
                  BaseReferences<
                    _$ApolloDatabase,
                    $SyncPositionTableTable,
                    SyncPositionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncPositionTableTableProcessedTableManager =
    ProcessedTableManager<
      _$ApolloDatabase,
      $SyncPositionTableTable,
      SyncPositionRow,
      $$SyncPositionTableTableFilterComposer,
      $$SyncPositionTableTableOrderingComposer,
      $$SyncPositionTableTableAnnotationComposer,
      $$SyncPositionTableTableCreateCompanionBuilder,
      $$SyncPositionTableTableUpdateCompanionBuilder,
      (
        SyncPositionRow,
        BaseReferences<
          _$ApolloDatabase,
          $SyncPositionTableTable,
          SyncPositionRow
        >,
      ),
      SyncPositionRow,
      PrefetchHooks Function()
    >;

class $ApolloDatabaseManager {
  final _$ApolloDatabase _db;
  $ApolloDatabaseManager(this._db);
  $$ConversationsTableTableTableManager get conversationsTable =>
      $$ConversationsTableTableTableManager(_db, _db.conversationsTable);
  $$MessagesTableTableTableManager get messagesTable =>
      $$MessagesTableTableTableManager(_db, _db.messagesTable);
  $$ActivityStepsTableTableTableManager get activityStepsTable =>
      $$ActivityStepsTableTableTableManager(_db, _db.activityStepsTable);
  $$OutboxMessagesTableTableTableManager get outboxMessagesTable =>
      $$OutboxMessagesTableTableTableManager(_db, _db.outboxMessagesTable);
  $$OutboxAttachmentsTableTableTableManager get outboxAttachmentsTable =>
      $$OutboxAttachmentsTableTableTableManager(
        _db,
        _db.outboxAttachmentsTable,
      );
  $$InboxCardsTableTableTableManager get inboxCardsTable =>
      $$InboxCardsTableTableTableManager(_db, _db.inboxCardsTable);
  $$InboxReadStateTableTableTableManager get inboxReadStateTable =>
      $$InboxReadStateTableTableTableManager(_db, _db.inboxReadStateTable);
  $$SyncPositionTableTableTableManager get syncPositionTable =>
      $$SyncPositionTableTableTableManager(_db, _db.syncPositionTable);
}
