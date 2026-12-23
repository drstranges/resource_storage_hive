import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:resource_storage/resource_storage.dart';
import 'package:resource_storage_hive/resource_storage_hive.dart';

class _FakePathProvider extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class _User {
  const _User(this.id, this.name);

  factory _User.fromJson(dynamic json) =>
      _User(json['id'] as int, json['name'] as String);

  final int id;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is _User && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

class _KeyWithResourceKey {
  const _KeyWithResourceKey(this.id);

  final int id;

  String get resourceKey => 'key_$id';
}

class _KeyWithToString {
  const _KeyWithToString(this.id);

  final int id;

  @override
  String toString() => 'plain_$id';
}

class _RecordingLogger implements ResourceLogger {
  final records = <(LoggerLevel, String)>[];

  @override
  void trace(
    LoggerLevel level,
    String message, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    records.add((level, message));
  }

  Iterable<String> messages(LoggerLevel level) =>
      records.where((r) => r.$1 == level).map((r) => r.$2);
}

HiveResourceStorage<String, int> _intStorage(
  String name, {
  TimestampProvider? timestampProvider,
  ResourceLogger? logger,
}) => HiveResourceStorage<String, int>(
  storageName: name,
  decode: (json) => json as int,
  timestampProvider: timestampProvider ?? const TimestampProvider(),
  logger: logger,
);

/// Closes all boxes, so the next request reads data from a disk
/// like after restart of an app.
Future<void> _closeDatabase() async =>
    (await HiveProvider.instance.ensureInitialized()).close();

void main() {
  late Directory directory;

  setUpAll(() {
    directory = Directory.systemTemp.createTempSync('resource_storage_hive');
    PathProviderPlatform.instance = _FakePathProvider(directory.path);
  });

  setUp(() => HiveResourceStorage.clearAllStorage());

  tearDownAll(() async {
    await _closeDatabase();
    directory.deleteSync(recursive: true);
  });

  group('HiveResourceStorage', () {
    test('returns null if there is no value', () async {
      expect(await _intStorage('test').getOrNull('key'), isNull);
    });

    test('stores value with current timestamp', () async {
      final storage = _intStorage('test');
      final before = DateTime.now().millisecondsSinceEpoch;
      await storage.put('key', 1);
      final after = DateTime.now().millisecondsSinceEpoch;

      final entry = await storage.getOrNull('key');
      expect(entry?.value, 1);
      expect(entry?.storeTime, inInclusiveRange(before, after));
    });

    test('stores value with timestamp of provider or explicit one', () async {
      final storage = _intStorage(
        'test',
        timestampProvider: TimestampProvider.from(() => 123),
      );
      await storage.put('a', 1);
      await storage.put('b', 2, storeTime: 0);
      expect((await storage.getOrNull('a'))?.storeTime, 123);
      expect((await storage.getOrNull('b'))?.storeTime, 0);
    });

    test('overrides value with the same key', () async {
      final storage = _intStorage('test');
      await storage.put('key', 1);
      await storage.put('key', 2);
      expect((await storage.getOrNull('key'))?.value, 2);
    });

    test('removes only requested value', () async {
      final storage = _intStorage('test');
      await storage.put('a', 1);
      await storage.put('b', 2);
      await storage.remove('a');
      await storage.remove('missing');
      expect(await storage.getOrNull('a'), isNull);
      expect((await storage.getOrNull('b'))?.value, 2);
    });

    test('clear deletes values of this storage only', () async {
      final first = _intStorage('first');
      final second = _intStorage('second');
      await first.put('key', 1);
      await second.put('key', 2);
      await first.clear();
      expect(await first.getOrNull('key'), isNull);
      expect((await second.getOrNull('key'))?.value, 2);
    });

    test('storages with the same name share data', () async {
      await _intStorage('shared').put('key', 1);
      expect((await _intStorage('shared').getOrNull('key'))?.value, 1);
      expect(await _intStorage('other').getOrNull('key'), isNull);
    });

    test('value is restored from disk', () async {
      final storage = HiveResourceStorage<String, List<_User>>(
        storageName: 'users',
        decode: (json) => (json as List).map(_User.fromJson).toList(),
        timestampProvider: TimestampProvider.from(() => 123),
      );
      await storage.put('key', const [_User(1, 'Jöhn ✓'), _User(2, 'Jane')]);
      await _closeDatabase();

      expect(
        Directory(
          '${directory.path}/hive_res_storage',
        ).listSync().map((f) => f.uri.pathSegments.last),
        contains('users.hive'),
      );
      final entry = await storage.getOrNull('key');
      expect(entry?.value, const [_User(1, 'Jöhn ✓'), _User(2, 'Jane')]);
      expect(entry?.storeTime, 123);
    });

    test('supports different types of values', () async {
      Future<void> check<V>(V value, StorageDecoder<V> decode) async {
        final storage = HiveResourceStorage<String, V>(
          storageName: 'types',
          decode: decode,
        );
        await storage.put('$V', value);
        expect((await storage.getOrNull('$V'))?.value, value);
      }

      await check<int>(1, (json) => json as int);
      await check<double>(1.5, (json) => json as double);
      await check<bool>(true, (json) => json as bool);
      await check<String>('text ✓', (json) => json as String);
      await check<List<String>>([
        'a',
        'b',
      ], (json) => (json as List).cast<String>());
      await check<Map<String, dynamic>>({
        'a': 1,
        'b': [1, 2],
      }, (json) => json as Map<String, dynamic>);
      await check<_User>(const _User(1, 'John'), _User.fromJson);
    });

    test('returns null and logs error if value can not be decoded', () async {
      final logger = _RecordingLogger();
      await _intStorage('test').put('key', 1);
      final storage = HiveResourceStorage<String, _User>(
        storageName: 'test',
        decode: _User.fromJson,
        logger: logger,
      );
      expect(await storage.getOrNull('key'), isNull);
      expect(logger.messages(LoggerLevel.error), isNotEmpty);

      // And the value can be replaced
      await storage.put('key', const _User(1, 'John'));
      expect((await storage.getOrNull('key'))?.value, const _User(1, 'John'));
    });

    test('throws if value can not be encoded', () async {
      final storage = HiveResourceStorage<String, Object>(
        storageName: 'test',
        decode: (json) => json as Object,
      );
      await expectLater(storage.put('key', Object()), throwsA(anything));
      expect(await storage.getOrNull('key'), isNull);
    });

    test('uses executor for encoding and decoding', () async {
      var tasks = 0;
      FutureOr<T> executor<T>(FutureOr<T> Function() task) {
        tasks++;
        return task();
      }

      final storage = HiveResourceStorage<String, int>(
        storageName: 'test',
        decode: (json) => json as int,
        executor: executor,
      );
      await storage.put('key', 1);
      expect(tasks, 1);
      await storage.getOrNull('key');
      expect(tasks, 2);
    });

    test('handles a lot of parallel requests', () async {
      final storage = _intStorage('test');
      await Future.wait(
        List.generate(200, (i) => storage.put('key_${i % 20}', i)),
      );
      final values = await Future.wait(
        List.generate(20, (i) => storage.getOrNull('key_$i')),
      );
      expect(values.map((e) => e?.value), List.generate(20, (i) => 180 + i));
    });

    test('clearAllStorage deletes data of all storages', () async {
      final first = _intStorage('first');
      final second = _intStorage('second');
      await first.put('key', 1);
      await second.put('key', 2);

      await HiveResourceStorage.clearAllStorage();
      expect(await first.getOrNull('key'), isNull);
      expect(await second.getOrNull('key'), isNull);

      // Storages can be used after clearing
      await first.put('key', 3);
      expect((await first.getOrNull('key'))?.value, 3);
    });

    test('toString contains storage name', () {
      expect(_intStorage('my_storage').toString(), contains('my_storage'));
    });
  });

  group('keys', () {
    test('object with resourceKey field is used as key', () async {
      final logger = _RecordingLogger();
      final storage = HiveResourceStorage<_KeyWithResourceKey, int>(
        storageName: 'test',
        decode: (json) => json as int,
        logger: logger,
      );
      await storage.put(const _KeyWithResourceKey(1), 1);
      await storage.put(const _KeyWithResourceKey(2), 2);
      expect((await storage.getOrNull(const _KeyWithResourceKey(1)))?.value, 1);
      expect((await storage.getOrNull(const _KeyWithResourceKey(2)))?.value, 2);
      expect((await _intStorage('test').getOrNull('key_1'))?.value, 1);
      expect(logger.messages(LoggerLevel.warning), isEmpty);
    });

    test('toString of other objects is used as key with warning', () async {
      final logger = _RecordingLogger();
      final storage = HiveResourceStorage<_KeyWithToString, int>(
        storageName: 'test',
        decode: (json) => json as int,
        logger: logger,
      );
      await storage.put(const _KeyWithToString(1), 1);
      expect((await storage.getOrNull(const _KeyWithToString(1)))?.value, 1);
      expect((await _intStorage('test').getOrNull('plain_1'))?.value, 1);
      expect(logger.messages(LoggerLevel.warning), isNotEmpty);
    });

    test('int and enum can be used as key', () async {
      final ints = HiveResourceStorage<int, int>(
        storageName: 'ints',
        decode: (json) => json as int,
      );
      await ints.put(1, 10);
      await ints.put(2, 20);
      expect((await ints.getOrNull(1))?.value, 10);
      expect((await ints.getOrNull(2))?.value, 20);

      final enums = HiveResourceStorage<LoggerLevel, int>(
        storageName: 'enums',
        decode: (json) => json as int,
      );
      await enums.put(LoggerLevel.debug, 1);
      await enums.put(LoggerLevel.error, 2);
      expect((await enums.getOrNull(LoggerLevel.debug))?.value, 1);
      expect((await enums.getOrNull(LoggerLevel.error))?.value, 2);
    });

    test('non ASCII keys are supported', () async {
      final storage = _intStorage('test');
      await storage.put('ключ', 1);
      await storage.put('鍵', 2);
      await storage.put('key ✓', 3);
      await _closeDatabase();
      expect((await storage.getOrNull('ключ'))?.value, 1);
      expect((await storage.getOrNull('鍵'))?.value, 2);
      expect((await storage.getOrNull('key ✓'))?.value, 3);
      await storage.remove('ключ');
      expect(await storage.getOrNull('ключ'), isNull);
      expect((await storage.getOrNull('鍵'))?.value, 2);
    });

    test('long keys are supported', () async {
      final storage = _intStorage('test');
      final prefix = 'https://example.com/${'path/' * 100}';
      await storage.put('${prefix}a', 1);
      await storage.put('${prefix}b', 2);
      await _closeDatabase();
      expect((await storage.getOrNull('${prefix}a'))?.value, 1);
      expect((await storage.getOrNull('${prefix}b'))?.value, 2);
      await storage.remove('${prefix}a');
      expect(await storage.getOrNull('${prefix}a'), isNull);
      expect((await storage.getOrNull('${prefix}b'))?.value, 2);
    });

    test('non ASCII keys longer than 255 bytes are supported', () async {
      final storage = _intStorage('test');
      // 200 chars, 400 bytes in UTF-8
      final key = 'ключ' * 50;
      await storage.put('short', 1);
      await storage.put(key, 2);
      await storage.put('after', 3);
      await _closeDatabase();
      expect((await storage.getOrNull('short'))?.value, 1);
      expect((await storage.getOrNull(key))?.value, 2);
      expect((await storage.getOrNull('after'))?.value, 3);
    });

    test('empty key is supported', () async {
      final storage = _intStorage('test');
      await storage.put('', 1);
      expect((await storage.getOrNull(''))?.value, 1);
    });
  });

  group('HiveResourceStorageProvider', () {
    const provider = HiveResourceStorageProvider();

    test('creates storage with requested name', () async {
      final storage = provider.createStorage<String, int>(
        storageName: 'provided',
        decode: (json) => json as int,
        timestampProvider: TimestampProvider.from(() => 5),
      );
      expect(storage, isA<HiveResourceStorage<String, int>>());
      await storage.put('key', 1);
      final entry = await _intStorage('provided').getOrNull('key');
      expect(entry?.value, 1);
      expect(entry?.storeTime, 5);
    });

    test('requires decoder', () {
      expect(
        () => provider.createStorage<String, int>(storageName: 'test'),
        throwsArgumentError,
      );
    });
  });
}
