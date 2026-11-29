import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/secure/secure_store.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/features/backup/backup_setup_parts.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

void main() {
  testWidgets(
    'ProviderList hides unconfigured OAuth providers and keeps self-hosted & local options',
    (tester) async {
      final prefs = await DevicePrefs.inMemory();
      final secure = MemorySecureStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsProvider.overrideWithValue(prefs),
            secureStoreProvider.overrideWithValue(secure),
          ],
          child: MaterialApp(
            theme: NestTheme.light(),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: const Scaffold(
              body: SingleChildScrollView(
                child: ProviderList(mode: ConnectMode.add),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Google Drive'), findsNothing);
      expect(find.text('OneDrive'), findsNothing);
      expect(find.text('Dropbox'), findsNothing);
      expect(find.text('pCloud'), findsNothing);

      expect(find.text('Nextcloud'), findsOneWidget);
      expect(find.text('WebDAV'), findsOneWidget);
      expect(find.text('S3-compatible'), findsOneWidget);
      expect(find.text('SFTP'), findsOneWidget);
      expect(find.text('Folder on this phone or another app'), findsOneWidget);
    },
  );
}
