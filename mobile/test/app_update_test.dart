import 'package:fifty30/core/app_update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('versions compare as numbers, not text', () {
    expect(compareVersions('0.8.10', '0.8.9'), 1);
    expect(compareVersions('0.8.1', '0.8.1'), 0);
    expect(compareVersions('app-v0.9.0', '0.8.12'), 1);
    expect(compareVersions('0.8', '0.8.1'), -1);
    expect(compareVersions('1.0.0+5', '1.0.0'), 0);
  });

  test('a newer app release is an update, with the APK to download', () {
    final release = {
      'tag_name': 'app-v0.8.2',
      'body': 'Faster pages.',
      'html_url': 'https://github.com/x/y/releases/tag/app-v0.8.2',
      'assets': [
        {'browser_download_url': 'https://github.com/x/y/releases/download/app-v0.8.2/fifty30-v0.8.2.apk'},
      ],
    };
    final update = updateFrom(release, '0.8.1')!;
    expect(update.version, '0.8.2');
    expect(update.notes, 'Faster pages.');
    expect(update.downloadUrl, endsWith('fifty30-v0.8.2.apk'));

    // The same or an older version, a local build, a draft or not an app tag: no update.
    expect(updateFrom(release, '0.8.2'), isNull);
    expect(updateFrom(release, '0.9.0'), isNull);
    expect(updateFrom(release, ''), isNull);
    expect(updateFrom({...release, 'prerelease': true}, '0.8.1'), isNull);
    expect(updateFrom({...release, 'tag_name': 'v2.0.0'}, '0.8.1'), isNull);
  });

  test('without an APK it points to the release page', () {
    final update = updateFrom({'tag_name': 'app-v1.0.0', 'html_url': 'https://github.com/x/y/releases/tag/app-v1.0.0'}, '0.8.1')!;
    expect(update.downloadUrl, 'https://github.com/x/y/releases/tag/app-v1.0.0');
  });
}
