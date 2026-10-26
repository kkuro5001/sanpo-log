// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $SpotsTable extends Spots with TableInfo<$SpotsTable, SpotRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SpotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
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
  @override
  late final GeneratedColumnWithTypeConverter<SpotCategory, String> category =
      GeneratedColumn<String>(
        'category',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<SpotCategory>($SpotsTable.$convertercategory);
  static const VerificationMeta _latMeta = const VerificationMeta('lat');
  @override
  late final GeneratedColumn<double> lat = GeneratedColumn<double>(
    'lat',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lonMeta = const VerificationMeta('lon');
  @override
  late final GeneratedColumn<double> lon = GeneratedColumn<double>(
    'lon',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _geohashMeta = const VerificationMeta(
    'geohash',
  );
  @override
  late final GeneratedColumn<String> geohash = GeneratedColumn<String>(
    'geohash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isChainMeta = const VerificationMeta(
    'isChain',
  );
  @override
  late final GeneratedColumn<bool> isChain = GeneratedColumn<bool>(
    'is_chain',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_chain" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  late final GeneratedColumnWithTypeConverter<Map<String, String>, String>
  tags = GeneratedColumn<String>(
    'tags',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  ).withConverter<Map<String, String>>($SpotsTable.$convertertags);
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    category,
    lat,
    lon,
    geohash,
    isChain,
    tags,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'spots';
  @override
  VerificationContext validateIntegrity(
    Insertable<SpotRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('lat')) {
      context.handle(
        _latMeta,
        lat.isAcceptableOrUnknown(data['lat']!, _latMeta),
      );
    } else if (isInserting) {
      context.missing(_latMeta);
    }
    if (data.containsKey('lon')) {
      context.handle(
        _lonMeta,
        lon.isAcceptableOrUnknown(data['lon']!, _lonMeta),
      );
    } else if (isInserting) {
      context.missing(_lonMeta);
    }
    if (data.containsKey('geohash')) {
      context.handle(
        _geohashMeta,
        geohash.isAcceptableOrUnknown(data['geohash']!, _geohashMeta),
      );
    } else if (isInserting) {
      context.missing(_geohashMeta);
    }
    if (data.containsKey('is_chain')) {
      context.handle(
        _isChainMeta,
        isChain.isAcceptableOrUnknown(data['is_chain']!, _isChainMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SpotRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SpotRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      category: $SpotsTable.$convertercategory.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}category'],
        )!,
      ),
      lat: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}lat'],
      )!,
      lon: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}lon'],
      )!,
      geohash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}geohash'],
      )!,
      isChain: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_chain'],
      )!,
      tags: $SpotsTable.$convertertags.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}tags'],
        )!,
      ),
    );
  }

  @override
  $SpotsTable createAlias(String alias) {
    return $SpotsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<SpotCategory, String, String> $convertercategory =
      const EnumNameConverter<SpotCategory>(SpotCategory.values);
  static TypeConverter<Map<String, String>, String> $convertertags =
      const _TagsConverter();
}

class SpotRow extends DataClass implements Insertable<SpotRow> {
  /// OSM の type + id に由来する一意な ID。差分同期の突き合わせキーにもなる。
  final String id;
  final String name;

  /// enum の name で保存する。ラベル(日本語)は表示の都合で変わりうるため。
  final SpotCategory category;
  final double lat;
  final double lon;

  /// 座標の geohash(9 文字)。前方一致でマス目ごとの入れ替えに使う。
  final String geohash;
  final bool isChain;
  final Map<String, String> tags;
  const SpotRow({
    required this.id,
    required this.name,
    required this.category,
    required this.lat,
    required this.lon,
    required this.geohash,
    required this.isChain,
    required this.tags,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    {
      map['category'] = Variable<String>(
        $SpotsTable.$convertercategory.toSql(category),
      );
    }
    map['lat'] = Variable<double>(lat);
    map['lon'] = Variable<double>(lon);
    map['geohash'] = Variable<String>(geohash);
    map['is_chain'] = Variable<bool>(isChain);
    {
      map['tags'] = Variable<String>($SpotsTable.$convertertags.toSql(tags));
    }
    return map;
  }

  SpotsCompanion toCompanion(bool nullToAbsent) {
    return SpotsCompanion(
      id: Value(id),
      name: Value(name),
      category: Value(category),
      lat: Value(lat),
      lon: Value(lon),
      geohash: Value(geohash),
      isChain: Value(isChain),
      tags: Value(tags),
    );
  }

  factory SpotRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SpotRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      category: $SpotsTable.$convertercategory.fromJson(
        serializer.fromJson<String>(json['category']),
      ),
      lat: serializer.fromJson<double>(json['lat']),
      lon: serializer.fromJson<double>(json['lon']),
      geohash: serializer.fromJson<String>(json['geohash']),
      isChain: serializer.fromJson<bool>(json['isChain']),
      tags: serializer.fromJson<Map<String, String>>(json['tags']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'category': serializer.toJson<String>(
        $SpotsTable.$convertercategory.toJson(category),
      ),
      'lat': serializer.toJson<double>(lat),
      'lon': serializer.toJson<double>(lon),
      'geohash': serializer.toJson<String>(geohash),
      'isChain': serializer.toJson<bool>(isChain),
      'tags': serializer.toJson<Map<String, String>>(tags),
    };
  }

  SpotRow copyWith({
    String? id,
    String? name,
    SpotCategory? category,
    double? lat,
    double? lon,
    String? geohash,
    bool? isChain,
    Map<String, String>? tags,
  }) => SpotRow(
    id: id ?? this.id,
    name: name ?? this.name,
    category: category ?? this.category,
    lat: lat ?? this.lat,
    lon: lon ?? this.lon,
    geohash: geohash ?? this.geohash,
    isChain: isChain ?? this.isChain,
    tags: tags ?? this.tags,
  );
  SpotRow copyWithCompanion(SpotsCompanion data) {
    return SpotRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      category: data.category.present ? data.category.value : this.category,
      lat: data.lat.present ? data.lat.value : this.lat,
      lon: data.lon.present ? data.lon.value : this.lon,
      geohash: data.geohash.present ? data.geohash.value : this.geohash,
      isChain: data.isChain.present ? data.isChain.value : this.isChain,
      tags: data.tags.present ? data.tags.value : this.tags,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SpotRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('category: $category, ')
          ..write('lat: $lat, ')
          ..write('lon: $lon, ')
          ..write('geohash: $geohash, ')
          ..write('isChain: $isChain, ')
          ..write('tags: $tags')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, category, lat, lon, geohash, isChain, tags);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SpotRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.category == this.category &&
          other.lat == this.lat &&
          other.lon == this.lon &&
          other.geohash == this.geohash &&
          other.isChain == this.isChain &&
          other.tags == this.tags);
}

class SpotsCompanion extends UpdateCompanion<SpotRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<SpotCategory> category;
  final Value<double> lat;
  final Value<double> lon;
  final Value<String> geohash;
  final Value<bool> isChain;
  final Value<Map<String, String>> tags;
  final Value<int> rowid;
  const SpotsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.category = const Value.absent(),
    this.lat = const Value.absent(),
    this.lon = const Value.absent(),
    this.geohash = const Value.absent(),
    this.isChain = const Value.absent(),
    this.tags = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SpotsCompanion.insert({
    required String id,
    required String name,
    required SpotCategory category,
    required double lat,
    required double lon,
    required String geohash,
    this.isChain = const Value.absent(),
    this.tags = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       category = Value(category),
       lat = Value(lat),
       lon = Value(lon),
       geohash = Value(geohash);
  static Insertable<SpotRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? category,
    Expression<double>? lat,
    Expression<double>? lon,
    Expression<String>? geohash,
    Expression<bool>? isChain,
    Expression<String>? tags,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (category != null) 'category': category,
      if (lat != null) 'lat': lat,
      if (lon != null) 'lon': lon,
      if (geohash != null) 'geohash': geohash,
      if (isChain != null) 'is_chain': isChain,
      if (tags != null) 'tags': tags,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SpotsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<SpotCategory>? category,
    Value<double>? lat,
    Value<double>? lon,
    Value<String>? geohash,
    Value<bool>? isChain,
    Value<Map<String, String>>? tags,
    Value<int>? rowid,
  }) {
    return SpotsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      geohash: geohash ?? this.geohash,
      isChain: isChain ?? this.isChain,
      tags: tags ?? this.tags,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(
        $SpotsTable.$convertercategory.toSql(category.value),
      );
    }
    if (lat.present) {
      map['lat'] = Variable<double>(lat.value);
    }
    if (lon.present) {
      map['lon'] = Variable<double>(lon.value);
    }
    if (geohash.present) {
      map['geohash'] = Variable<String>(geohash.value);
    }
    if (isChain.present) {
      map['is_chain'] = Variable<bool>(isChain.value);
    }
    if (tags.present) {
      map['tags'] = Variable<String>(
        $SpotsTable.$convertertags.toSql(tags.value),
      );
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SpotsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('category: $category, ')
          ..write('lat: $lat, ')
          ..write('lon: $lon, ')
          ..write('geohash: $geohash, ')
          ..write('isChain: $isChain, ')
          ..write('tags: $tags, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SpotCellsTable extends SpotCells
    with TableInfo<$SpotCellsTable, SpotCellRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SpotCellsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _geohashMeta = const VerificationMeta(
    'geohash',
  );
  @override
  late final GeneratedColumn<String> geohash = GeneratedColumn<String>(
    'geohash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [geohash, fetchedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'spot_cells';
  @override
  VerificationContext validateIntegrity(
    Insertable<SpotCellRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('geohash')) {
      context.handle(
        _geohashMeta,
        geohash.isAcceptableOrUnknown(data['geohash']!, _geohashMeta),
      );
    } else if (isInserting) {
      context.missing(_geohashMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {geohash};
  @override
  SpotCellRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SpotCellRow(
      geohash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}geohash'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $SpotCellsTable createAlias(String alias) {
    return $SpotCellsTable(attachedDatabase, alias);
  }
}

class SpotCellRow extends DataClass implements Insertable<SpotCellRow> {
  /// geohash のマス目(spotCellPrecision 文字)。
  final String geohash;
  final DateTime fetchedAt;
  const SpotCellRow({required this.geohash, required this.fetchedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['geohash'] = Variable<String>(geohash);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  SpotCellsCompanion toCompanion(bool nullToAbsent) {
    return SpotCellsCompanion(
      geohash: Value(geohash),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory SpotCellRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SpotCellRow(
      geohash: serializer.fromJson<String>(json['geohash']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'geohash': serializer.toJson<String>(geohash),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  SpotCellRow copyWith({String? geohash, DateTime? fetchedAt}) => SpotCellRow(
    geohash: geohash ?? this.geohash,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
  SpotCellRow copyWithCompanion(SpotCellsCompanion data) {
    return SpotCellRow(
      geohash: data.geohash.present ? data.geohash.value : this.geohash,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SpotCellRow(')
          ..write('geohash: $geohash, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(geohash, fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SpotCellRow &&
          other.geohash == this.geohash &&
          other.fetchedAt == this.fetchedAt);
}

class SpotCellsCompanion extends UpdateCompanion<SpotCellRow> {
  final Value<String> geohash;
  final Value<DateTime> fetchedAt;
  final Value<int> rowid;
  const SpotCellsCompanion({
    this.geohash = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SpotCellsCompanion.insert({
    required String geohash,
    required DateTime fetchedAt,
    this.rowid = const Value.absent(),
  }) : geohash = Value(geohash),
       fetchedAt = Value(fetchedAt);
  static Insertable<SpotCellRow> custom({
    Expression<String>? geohash,
    Expression<DateTime>? fetchedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (geohash != null) 'geohash': geohash,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SpotCellsCompanion copyWith({
    Value<String>? geohash,
    Value<DateTime>? fetchedAt,
    Value<int>? rowid,
  }) {
    return SpotCellsCompanion(
      geohash: geohash ?? this.geohash,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (geohash.present) {
      map['geohash'] = Variable<String>(geohash.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SpotCellsCompanion(')
          ..write('geohash: $geohash, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $SpotsTable spots = $SpotsTable(this);
  late final $SpotCellsTable spotCells = $SpotCellsTable(this);
  late final Index spotsLatLon = Index(
    'spots_lat_lon',
    'CREATE INDEX spots_lat_lon ON spots (lat, lon)',
  );
  late final Index spotsGeohash = Index(
    'spots_geohash',
    'CREATE INDEX spots_geohash ON spots (geohash)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    spots,
    spotCells,
    spotsLatLon,
    spotsGeohash,
  ];
}

typedef $$SpotsTableCreateCompanionBuilder =
    SpotsCompanion Function({
      required String id,
      required String name,
      required SpotCategory category,
      required double lat,
      required double lon,
      required String geohash,
      Value<bool> isChain,
      Value<Map<String, String>> tags,
      Value<int> rowid,
    });
typedef $$SpotsTableUpdateCompanionBuilder =
    SpotsCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<SpotCategory> category,
      Value<double> lat,
      Value<double> lon,
      Value<String> geohash,
      Value<bool> isChain,
      Value<Map<String, String>> tags,
      Value<int> rowid,
    });

class $$SpotsTableFilterComposer extends Composer<_$AppDatabase, $SpotsTable> {
  $$SpotsTableFilterComposer({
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

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<SpotCategory, SpotCategory, String>
  get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<double> get lat => $composableBuilder(
    column: $table.lat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get lon => $composableBuilder(
    column: $table.lon,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get geohash => $composableBuilder(
    column: $table.geohash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isChain => $composableBuilder(
    column: $table.isChain,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<
    Map<String, String>,
    Map<String, String>,
    String
  >
  get tags => $composableBuilder(
    column: $table.tags,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );
}

class $$SpotsTableOrderingComposer
    extends Composer<_$AppDatabase, $SpotsTable> {
  $$SpotsTableOrderingComposer({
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

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get lat => $composableBuilder(
    column: $table.lat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get lon => $composableBuilder(
    column: $table.lon,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get geohash => $composableBuilder(
    column: $table.geohash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isChain => $composableBuilder(
    column: $table.isChain,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tags => $composableBuilder(
    column: $table.tags,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SpotsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SpotsTable> {
  $$SpotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumnWithTypeConverter<SpotCategory, String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<double> get lat =>
      $composableBuilder(column: $table.lat, builder: (column) => column);

  GeneratedColumn<double> get lon =>
      $composableBuilder(column: $table.lon, builder: (column) => column);

  GeneratedColumn<String> get geohash =>
      $composableBuilder(column: $table.geohash, builder: (column) => column);

  GeneratedColumn<bool> get isChain =>
      $composableBuilder(column: $table.isChain, builder: (column) => column);

  GeneratedColumnWithTypeConverter<Map<String, String>, String> get tags =>
      $composableBuilder(column: $table.tags, builder: (column) => column);
}

class $$SpotsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SpotsTable,
          SpotRow,
          $$SpotsTableFilterComposer,
          $$SpotsTableOrderingComposer,
          $$SpotsTableAnnotationComposer,
          $$SpotsTableCreateCompanionBuilder,
          $$SpotsTableUpdateCompanionBuilder,
          (SpotRow, BaseReferences<_$AppDatabase, $SpotsTable, SpotRow>),
          SpotRow,
          PrefetchHooks Function()
        > {
  $$SpotsTableTableManager(_$AppDatabase db, $SpotsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SpotsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SpotsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SpotsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<SpotCategory> category = const Value.absent(),
                Value<double> lat = const Value.absent(),
                Value<double> lon = const Value.absent(),
                Value<String> geohash = const Value.absent(),
                Value<bool> isChain = const Value.absent(),
                Value<Map<String, String>> tags = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SpotsCompanion(
                id: id,
                name: name,
                category: category,
                lat: lat,
                lon: lon,
                geohash: geohash,
                isChain: isChain,
                tags: tags,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required SpotCategory category,
                required double lat,
                required double lon,
                required String geohash,
                Value<bool> isChain = const Value.absent(),
                Value<Map<String, String>> tags = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SpotsCompanion.insert(
                id: id,
                name: name,
                category: category,
                lat: lat,
                lon: lon,
                geohash: geohash,
                isChain: isChain,
                tags: tags,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SpotsTable, SpotRow>(table),
                  BaseReferences<_$AppDatabase, $SpotsTable, SpotRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SpotsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SpotsTable,
      SpotRow,
      $$SpotsTableFilterComposer,
      $$SpotsTableOrderingComposer,
      $$SpotsTableAnnotationComposer,
      $$SpotsTableCreateCompanionBuilder,
      $$SpotsTableUpdateCompanionBuilder,
      (SpotRow, BaseReferences<_$AppDatabase, $SpotsTable, SpotRow>),
      SpotRow,
      PrefetchHooks Function()
    >;
typedef $$SpotCellsTableCreateCompanionBuilder =
    SpotCellsCompanion Function({
      required String geohash,
      required DateTime fetchedAt,
      Value<int> rowid,
    });
typedef $$SpotCellsTableUpdateCompanionBuilder =
    SpotCellsCompanion Function({
      Value<String> geohash,
      Value<DateTime> fetchedAt,
      Value<int> rowid,
    });

class $$SpotCellsTableFilterComposer
    extends Composer<_$AppDatabase, $SpotCellsTable> {
  $$SpotCellsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get geohash => $composableBuilder(
    column: $table.geohash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SpotCellsTableOrderingComposer
    extends Composer<_$AppDatabase, $SpotCellsTable> {
  $$SpotCellsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get geohash => $composableBuilder(
    column: $table.geohash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SpotCellsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SpotCellsTable> {
  $$SpotCellsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get geohash =>
      $composableBuilder(column: $table.geohash, builder: (column) => column);

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$SpotCellsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SpotCellsTable,
          SpotCellRow,
          $$SpotCellsTableFilterComposer,
          $$SpotCellsTableOrderingComposer,
          $$SpotCellsTableAnnotationComposer,
          $$SpotCellsTableCreateCompanionBuilder,
          $$SpotCellsTableUpdateCompanionBuilder,
          (
            SpotCellRow,
            BaseReferences<_$AppDatabase, $SpotCellsTable, SpotCellRow>,
          ),
          SpotCellRow,
          PrefetchHooks Function()
        > {
  $$SpotCellsTableTableManager(_$AppDatabase db, $SpotCellsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SpotCellsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SpotCellsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SpotCellsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> geohash = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SpotCellsCompanion(
                geohash: geohash,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String geohash,
                required DateTime fetchedAt,
                Value<int> rowid = const Value.absent(),
              }) => SpotCellsCompanion.insert(
                geohash: geohash,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SpotCellsTable, SpotCellRow>(table),
                  BaseReferences<_$AppDatabase, $SpotCellsTable, SpotCellRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SpotCellsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SpotCellsTable,
      SpotCellRow,
      $$SpotCellsTableFilterComposer,
      $$SpotCellsTableOrderingComposer,
      $$SpotCellsTableAnnotationComposer,
      $$SpotCellsTableCreateCompanionBuilder,
      $$SpotCellsTableUpdateCompanionBuilder,
      (
        SpotCellRow,
        BaseReferences<_$AppDatabase, $SpotCellsTable, SpotCellRow>,
      ),
      SpotCellRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$SpotsTableTableManager get spots =>
      $$SpotsTableTableManager(_db, _db.spots);
  $$SpotCellsTableTableManager get spotCells =>
      $$SpotCellsTableTableManager(_db, _db.spotCells);
}
