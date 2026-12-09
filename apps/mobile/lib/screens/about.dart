import 'package:flutter/material.dart';

const buildCommit = String.fromEnvironment('BUILD_COMMIT', defaultValue: 'unknown');
const buildNumber = String.fromEnvironment('BUILD_NUMBER', defaultValue: 'local');
const buildDate = String.fromEnvironment('BUILD_DATE', defaultValue: 'unknown');

void showDigiNestAbout(BuildContext context) {
  showAboutDialog(
    context: context,
    applicationName: 'DigiNest',
    applicationVersion: '0.1.0+$buildNumber',
    children: [
      const SizedBox(height: 8),
      const SelectableText('Commit: $buildCommit'),
      const Text('Built: $buildDate'),
    ],
  );
}
