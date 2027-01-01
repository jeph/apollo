import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

const _library = 'apollo_shared';

/// Builds the Kotlin that Apollo shares between platforms for the desktop.
/// Android uses the same module through its own Gradle build.
Future<void> main(List<String> arguments) => build(arguments, (
  input,
  output,
) async {
  if (!input.config.buildCodeAssets) return;
  final code = input.config.code;
  final target = switch ((code.targetOS, code.targetArchitecture)) {
    (OS.macOS, Architecture.arm64) => 'macosArm64',
    (OS.windows, Architecture.x64) => 'mingwX64',
    _ => null,
  };
  if (target == null) return;

  final shared = input.packageRoot.resolve('shared/');
  // Flutter links only release and profile builds. The debug library is
  // slower, but Kotlin builds it in a third of the time.
  final type = input.config.linkingEnabled ? 'release' : 'debug';
  await _runGradle(
    shared,
    'link${_capitalized(type)}Shared${_capitalized(target)}',
  );

  final name = code.targetOS.dylibFileName(_library);
  final library = input.outputDirectory.resolve(name);
  await File.fromUri(shared.resolve('build/bin/$target/${type}Shared/$name'))
      .copy(library.toFilePath());
  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: 'shared/native/$_library.dart',
      linkMode: DynamicLoadingBundled(),
      file: library,
    ),
  );

  final sources = shared.resolve('src/');
  output.dependencies.addAll([
    shared.resolve('build.gradle.kts'),
    shared.resolve('settings.gradle.kts'),
    shared.resolve('gradle.properties'),
    shared.resolve('gradle/wrapper/gradle-wrapper.properties'),
    // States the Kotlin version.
    input.packageRoot.resolve('android/settings.gradle.kts'),
    sources,
    for (final set in Directory.fromUri(sources).listSync())
      if (set is Directory && set.path.endsWith('Main')) ...[
        set.uri,
        for (final entry in set.listSync(recursive: true)) entry.uri,
      ],
  ]);
});

Future<void> _runGradle(Uri shared, String task) async {
  final java = await _findJava();
  final result = await Process.run(
    shared.resolve(Platform.isWindows ? 'gradlew.bat' : 'gradlew').toFilePath(),
    ['--console=plain', '--quiet', task],
    workingDirectory: shared.toFilePath(),
    environment: {'JAVA_HOME': ?java},
    runInShell: Platform.isWindows,
  );
  stdout.write(result.stdout);
  if (result.exitCode == 0) return;
  final errors = '${result.stdout}${result.stderr}';
  if (_offline.hasMatch(errors)) {
    _fail(
      InfraError(
        message:
            "Could not download what Apollo's shared Kotlin needs. "
            'Connect to the internet and build again. The first build '
            'downloads Gradle and the Kotlin compiler, about 800 MB.',
      ),
    );
  }
  _fail(
    BuildError(message: "$errors\nCould not build Apollo's shared Kotlin."),
  );
}

final _offline = RegExp(
  r'java\.net\.\w+Exception|Cannot download a dependency|Could not (GET|HEAD)',
);

/// The JDK to use when Java isn't on the PATH. A hook can't read JAVA_HOME,
/// because Flutter passes on only a few environment variables.
Future<String?> _findJava() async {
  try {
    final java = await Process.run('java', ['-version']);
    if (java.exitCode == 0) return null;
  } on ProcessException {
    // Windows has no Java on the PATH. A Mac has a stand-in that fails.
  }
  final studio = Platform.isWindows
      ? r'C:\Program Files\Android\Android Studio\jbr'
      : '/Applications/Android Studio.app/Contents/jbr/Contents/Home';
  if (Directory(studio).existsSync()) return studio;
  _fail(
    InfraError(
      message:
          "Apollo's shared Kotlin needs Java. Install JDK 21 and put it on "
          'the PATH, or install Android Studio, which brings its own.',
    ),
  );
}

/// Flutter prints the stack trace with the message, where it only distracts.
Never _fail(HookError error) =>
    Error.throwWithStackTrace(error, StackTrace.empty);

String _capitalized(String word) => word[0].toUpperCase() + word.substring(1);
