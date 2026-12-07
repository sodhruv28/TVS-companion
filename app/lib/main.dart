import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'providers/app_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final container = ProviderContainer();
  final db = container.read(appDatabaseProvider);
  await db.seedDefaultsIfNeeded();
  try {
    await container.read(syncControllerProvider.notifier).refreshStatus();
  } catch (e) {
    debugPrint('Sync session preload skipped: $e');
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const IQubeApp(),
    ),
  );

  // Schedule reminders asynchronously after first frame so startup stays fast.
  Future.microtask(() async {
    try {
      final notif = container.read(notificationServiceProvider);
      await notif.init();
      final activeItems =
          await container.read(serviceRepositoryProvider).getActiveItems();
      final settings =
          await container.read(settingsRepositoryProvider).getSettings();
      await notif.rescheduleAll(
        activeItems,
        leadDays: settings.reminderLeadDays,
      );
    } catch (e) {
      debugPrint('Notification startup init skipped: $e');
    }
  });
}
