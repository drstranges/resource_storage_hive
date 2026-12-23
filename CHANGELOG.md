## 1.0.0
* Add initial implementation of resource storage based on hive with json converter

## 1.0.1
* Set lover Dart sdk requirements

## 1.0.2
* Upgrade resource_storage version to 1.0.2

## 1.1.0
* Require Dart 3.8 and Flutter 3.32
* Fix error and corruption of the storage box on storing a value with a key longer than 255 bytes
* Add tests

## 2.0.0
* Migrate from discontinued `hive` to `hive_ce` (community edition of Hive).
  Stored data is kept: the file format and the location of the data are the same.

**Breaking changes**

* `HiveProvider.ensureInitialized()` returns `HiveImpl` of `hive_ce` and `HiveProvider.registerAdapters`
  accepts `TypeAdapter` of `hive_ce`. If you use `HiveProvider` directly,
  replace `package:hive/hive.dart` with `package:hive_ce/hive_ce.dart`.
