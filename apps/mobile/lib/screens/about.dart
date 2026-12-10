import 'package:flutter/material.dart';

const _buildCommit = String.fromEnvironment('BUILD_COMMIT', defaultValue: 'unknown');
const _buildNumber = String.fromEnvironment('BUILD_NUMBER', defaultValue: 'local');
const _buildDate = String.fromEnvironment('BUILD_DATE', defaultValue: 'unknown');

void showDigiNestAbout(BuildContext context) {
  showAboutDialog(
    context: context,
    applicationName: 'DigiNest',
    applicationVersion: '0.1.0+$_buildNumber',
    children: [
      const SizedBox(height: 8),
      SelectableText('Commit: $_buildCommit'),
      Text('Built: $_buildDate'),
    ],
  );
}
