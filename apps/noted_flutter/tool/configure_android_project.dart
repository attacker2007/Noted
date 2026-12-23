import 'dart:io';

const String _applicationId = 'io.github.attacker2007.noted';
const String _appLabel = 'Noted';

const String _keystoreImports = '''
import java.io.FileInputStream
import java.util.Properties

''';

const String _keystoreLoaderBlock = '''
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {''';

const String _signingConfigsBlock = '''
    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {''';

const String _releaseSigningAssignment = '''
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }''';

void main(List<String> args) {
  final requireReleaseSigning = args.contains('--require-release-signing');

  final keyPropsFile = File('android/key.properties');
  final keystoreFile = File('android/app/upload-keystore.jks');
  if (requireReleaseSigning) {
    if (!keyPropsFile.existsSync()) {
      stderr.writeln(
        'ERROR: Missing required signing file: ${keyPropsFile.path}',
      );
      exit(1);
    }
    if (!keystoreFile.existsSync()) {
      stderr.writeln(
        'ERROR: Missing required keystore file: ${keystoreFile.path}',
      );
      exit(1);
    }
  }

  final gradleFile = File('android/app/build.gradle.kts');
  if (!gradleFile.existsSync()) {
    stderr.writeln('ERROR: File not found: ${gradleFile.path}');
    exit(1);
  }
  final manifestFile = File('android/app/src/main/AndroidManifest.xml');
  if (!manifestFile.existsSync()) {
    stderr.writeln('ERROR: File not found: ${manifestFile.path}');
    exit(1);
  }

  var gradle = gradleFile.readAsStringSync();

  final appIdPattern = RegExp(r'applicationId\s*=\s*"[^"]*"');
  if (!appIdPattern.hasMatch(gradle)) {
    stderr.writeln('ERROR: Could not find applicationId in ${gradleFile.path}');
    exit(1);
  }
  gradle = gradle.replaceFirst(
    appIdPattern,
    'applicationId = "$_applicationId"',
  );

  if (!gradle.contains('import java.util.Properties')) {
    gradle = '$_keystoreImports$gradle';
  }

  if (!gradle.contains('val keystorePropertiesFile =')) {
    final androidBlockPattern = RegExp(r'^android\s*\{', multiLine: true);
    if (!androidBlockPattern.hasMatch(gradle)) {
      stderr.writeln(
        'ERROR: Could not find android { block in ${gradleFile.path}',
      );
      exit(1);
    }
    gradle = gradle.replaceFirst(androidBlockPattern, _keystoreLoaderBlock);
  }

  if (!gradle.contains('signingConfigs {')) {
    final buildTypesPattern = RegExp(r'^\s*buildTypes\s*\{', multiLine: true);
    if (!buildTypesPattern.hasMatch(gradle)) {
      stderr.writeln(
        'ERROR: Could not find buildTypes { block in ${gradleFile.path}',
      );
      exit(1);
    }
    gradle = gradle.replaceFirst(buildTypesPattern, _signingConfigsBlock);
  }

  if (!gradle.contains('signingConfigs.getByName("release")')) {
    final debugSigningPattern = RegExp(
      r'^\s*signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
      multiLine: true,
    );
    if (!debugSigningPattern.hasMatch(gradle)) {
      stderr.writeln(
        'ERROR: Could not find debug signingConfig assignment in ${gradleFile.path}',
      );
      exit(1);
    }
    gradle = gradle.replaceFirst(
      debugSigningPattern,
      _releaseSigningAssignment,
    );
  }

  gradleFile.writeAsStringSync(gradle);

  var manifest = manifestFile.readAsStringSync();
  final labelPattern = RegExp(r'android:label="[^"]*"');
  if (!labelPattern.hasMatch(manifest)) {
    stderr.writeln(
      'ERROR: Could not find android:label in ${manifestFile.path}',
    );
    exit(1);
  }
  manifest = manifest.replaceFirst(labelPattern, 'android:label="$_appLabel"');
  manifestFile.writeAsStringSync(manifest);

  stdout.writeln(
    'Configured Android project: applicationId=$_applicationId, label=$_appLabel, '
    'releaseSigning=${requireReleaseSigning ? 'required' : 'optional'}.',
  );
}
