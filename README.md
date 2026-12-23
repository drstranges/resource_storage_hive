## Hive Resource Storage
[![pub package](https://img.shields.io/pub/v/resource_storage_hive.svg)](https://pub.dev/packages/resource_storage_hive)

Simple implementation of persistent resource storage for [cached_resource](https://pub.dev/packages/cached_resource) package,
based on [hive_ce](https://pub.dev/packages/hive_ce) (community edition of Hive, the maintained fork
of [hive](https://pub.dev/packages/hive)) that stores a value as a JSON string.

## Usage

Add `resource_storage_hive` as a dependency in your pubspec.yaml file.

```yaml
dependencies:
  cached_resource: ^1.3.0
  resource_storage_hive: ^2.0.0
```

Requires Dart 3.8 and Flutter 3.32 or newer.

Then provide the storage factory before the first usage of `CachedResource.persistent`:

```dart
void main() {
  ResourceConfig.setup(
    persistentStorageFactory: const HiveResourceStorageProvider(),
  );

  runApp(const MyApp());
}
```

### Warning: upgrade from versions before 2.0.0

Since version 2.0.0 the package uses `hive_ce` instead of discontinued `hive`.

* Stored data is kept: `hive_ce` uses the same file format, and the data is stored in the same folder.
  Data written by version 1.x is read by version 2.0.0 (and vice versa).
* Breaking change only if you use `HiveProvider` directly: `HiveProvider.ensureInitialized()` returns
  `HiveImpl` of `hive_ce` and `HiveProvider.registerAdapters` accepts `TypeAdapter` of `hive_ce` now.
  Replace `import 'package:hive/hive.dart'` with `import 'package:hive_ce/hive_ce.dart'` for such code.
* If you use only `HiveResourceStorage` and `HiveResourceStorageProvider`, no changes are required.
  Your application can still use `hive` for its own boxes, the packages do not conflict.

## Components

1. `HiveResourceStorage`: persistent resource storage based on Hive database.
2. `HiveResourceStorageProvider`: factory to use for configuration of `cached_resource`.
3. `HiveProvider`: helper class to create separate instance of Hive database. Can be used to customize Hive instance.

## Notes

* Values are stored in a separate Hive instance in the `hive_res_storage` folder of
  the application documents directory, so the storage does not intersect with other
  Hive boxes of an application. Web is not supported.
* A key of a resource can be a `String` or any object with `String resourceKey` field.
  For other objects `toString()` is used.
* Hive can not store a key longer than 255 bytes (in UTF-8). Since version 1.1.0 such keys
  are replaced by their SHA-256 hash. Shorter keys are stored as is.
* If a stored value can not be decoded (for example, after the model was changed),
  the storage returns nothing for the key, so the resource will be fetched again.

## Tests

Run unit tests of the package:

```shell
flutter test
```

To check the package together with [cached_resource](https://pub.dev/packages/cached_resource)
on an emulator or a device, see the
[pre-release check](https://github.com/drstranges/cached_resource#pre-release-check).
