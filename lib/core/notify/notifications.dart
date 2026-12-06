import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:nm_flat/core/domain/reminder_rules.dart';
import 'package:nm_flat/core/nav/routes.dart';
import 'package:nm_flat/core/notify/background_tasks.dart';
import 'package:nm_flat/core/notify/notification_actions.dart';
import 'package:nm_flat/core/time/dates.dart';
import 'package:nm_flat/core/ui/formatters.dart';
import 'package:nm_flat/core/util/money.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';
import 'package:nm_flat/l10n/gen/app_localizations_en.dart';

final plugin = FlutterLocalNotificationsPlugin();

typedef Reader = T Function<T>(ProviderListenable<T> provider);

Future<void>? _initFuture;
bool _tzInitialized = false;
bool _tzHasLocal = false;

/// Initializes the timezone database and sets `tz.local` from the device's
/// native IANA timezone (falling back safely to UTC conversion if unavailable).
Future<void> ensureTimeZoneInitialized() async {
  if (!_tzInitialized) {
    tzdata.initializeTimeZones();
    _tzInitialized = true;
  }
  if (_tzHasLocal) return;
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(info.identifier));
    _tzHasLocal = true;
  } on Object {
    // Headless test environment or unrecognized timezone ID: fall back to
    // converting local DateTime to UTC in _toTzDateTime.
  }
}

tz.TZDateTime _toTzDateTime(DateTime localTime) {
  if (_tzHasLocal) {
    return tz.TZDateTime(
      tz.local,
      localTime.year,
      localTime.month,
      localTime.day,
      localTime.hour,
      localTime.minute,
      localTime.second,
    );
  }
  return tz.TZDateTime.from(localTime.toUtc(), tz.UTC);
}

AndroidFlutterLocalNotificationsPlugin? androidNotificationsPlugin() {
  try {
    return plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
  } catch (_) {
    return null;
  }
}

int stableId(String key) {
  var h = 0x811c9dc5;
  for (final c in key.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

Future<void> initNotifications({
  required void Function(NotificationResponse) onResponse,
}) {
  final future = _doInitNotifications(onResponse: onResponse);
  _initFuture = future;
  return future;
}

/// Ensures [plugin] and the local timezone are initialized before scheduling
/// or showing notifications (safe to call from foreground or background).
Future<void> ensureNotificationsInitialized() async {
  final pending = _initFuture;
  if (pending != null) {
    try {
      await pending;
    } on Object {
      // Fall through and retry initialization below.
      _initFuture = null;
    }
  }
  if (_initFuture == null) {
    final future = _doInitNotifications(
      onResponse: NotificationRouter.instance.handle,
    );
    _initFuture = future;
    try {
      await future;
    } on Object {
      _initFuture = null;
      rethrow;
    }
  }
  await ensureTimeZoneInitialized();
}

Future<void> _doInitNotifications({
  required void Function(NotificationResponse) onResponse,
}) async {
  await ensureTimeZoneInitialized();
  const settings = InitializationSettings(
    android: AndroidInitializationSettings('ic_stat_nest'),
  );
  await plugin.initialize(
    settings: settings,
    onDidReceiveNotificationResponse: onResponse,
    onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
  );

  final android = androidNotificationsPlugin();
  if (android == null) return;

  final AppLocalizations l10n = AppLocalizationsEn();
  final channels = [
    AndroidNotificationChannel(
      'staff',
      l10n.notifChannelStaff,
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'tasks',
      l10n.notifChannelTasks,
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'money',
      l10n.notifChannelMoney,
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'backup',
      l10n.notifChannelBackup,
      importance: Importance.defaultImportance,
    ),
    AndroidNotificationChannel(
      'home',
      l10n.notifChannelHome,
      importance: Importance.defaultImportance,
    ),
  ];
  for (final ch in channels) {
    await android.createNotificationChannel(ch);
  }
}

({
  String body,
  NotificationDetails details,
  String payload,
}) _buildReminderContent(PlannedReminder r, AppLocalizations l10n) {
  final String channelId;
  final String channelName;
  final String body;
  final String route;
  final List<AndroidNotificationAction> actions;

  switch (r.kind) {
    case ReminderKind.arrival:
      channelId = 'staff';
      channelName = l10n.notifChannelStaff;
      final name = r.data['name'] as String? ?? '';
      final hhmm = r.data['time'] as String? ?? '09:00';
      final parts = hhmm.split(':');
      final h = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 9) : 9;
      final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
      final day = Dates.parse('2026-01-01');
      final timeLabel = Formatters.time12(
        DateTime(day.year, day.month, day.day, h, m),
      );
      body = l10n.notifArrivalBody(name, timeLabel);
      route = Routes.today;
      actions = [
        AndroidNotificationAction('mark_in', l10n.notifMarkInNow),
        AndroidNotificationAction('leave_today', l10n.notifOnLeaveToday),
      ];
    case ReminderKind.digest:
      channelId = 'tasks';
      channelName = l10n.notifChannelTasks;
      final count = r.data['count'] as int? ?? 0;
      final list =
          (r.data['titles'] as List?)?.whereType<String>().toList() ??
          const <String>[];
      body = l10n.notifDigestBody(count, list.take(2).join(', '));
      route = Routes.tasks;
      actions = const [];
    case ReminderKind.afternoonTasks:
      channelId = 'tasks';
      channelName = l10n.notifChannelTasks;
      final count = r.data['count'] as int? ?? 0;
      final list =
          (r.data['titles'] as List?)?.whereType<String>().toList() ??
          const <String>[];
      body = l10n.notifTasksAfternoonBody(count, list.take(2).join(', '));
      route = Routes.tasks;
      actions = const [];
    case ReminderKind.nightTasks:
      channelId = 'tasks';
      channelName = l10n.notifChannelTasks;
      final count = r.data['count'] as int? ?? 0;
      final list =
          (r.data['titles'] as List?)?.whereType<String>().toList() ??
          const <String>[];
      body = l10n.notifTasksNightBody(count, list.take(2).join(', '));
      route = Routes.tasks;
      actions = const [];
    case ReminderKind.bill:
      channelId = 'money';
      channelName = l10n.notifChannelMoney;
      final billName = r.data['name'] as String? ?? '';
      final usual = r.data['usual'] as int? ?? 0;
      final formatted = Money.format(usual);
      body = l10n.notifBillBody(billName, formatted);
      route = Routes.money;
      actions = [
        AndroidNotificationAction('bill_paid', l10n.notifPaidAmount(formatted)),
        AndroidNotificationAction(
          'open',
          l10n.notifOpen,
          showsUserInterface: true,
        ),
      ];
    case ReminderKind.evening:
      channelId = 'money';
      channelName = l10n.notifChannelMoney;
      body = l10n.notifEveningBody;
      route = '${Routes.money}?add=1';
      actions = const [];
  }

  final payload = jsonEncode(<String, Object?>{
    ...r.data,
    'key': r.key,
    'kind': r.kind.name,
    'route': route,
  });

  final details = NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      channelName,
      icon: 'ic_stat_nest',
      importance: Importance.high,
      priority: Priority.high,
      actions: actions,
    ),
  );

  return (body: body, details: details, payload: payload);
}

Future<void> showReminder(PlannedReminder r, AppLocalizations l10n) async {
  try {
    await ensureNotificationsInitialized();
  } on Object {
    // Allow direct calls in headless tests where platform channels are absent.
  }
  final built = _buildReminderContent(r, l10n);
  await plugin.show(
    id: stableId(r.key),
    title: l10n.notifAppName,
    body: built.body,
    notificationDetails: built.details,
    payload: built.payload,
  );
}

/// Schedules [r] directly with Android's `AlarmManager` via
/// `flutter_local_notifications` so it fires reliably even in Doze mode,
/// after the app is swiped away, and across device reboots.
Future<void> scheduleReminder(PlannedReminder r, AppLocalizations l10n) async {
  await ensureNotificationsInitialized();
  final built = _buildReminderContent(r, l10n);
  final scheduledDate = _toTzDateTime(r.at);
  final android = androidNotificationsPlugin();
  var scheduleMode = AndroidScheduleMode.inexactAllowWhileIdle;
  if (android != null) {
    try {
      if ((await android.canScheduleExactNotifications()) == true) {
        scheduleMode = AndroidScheduleMode.exactAllowWhileIdle;
      }
    } on Object {
      scheduleMode = AndroidScheduleMode.inexactAllowWhileIdle;
    }
  }
  await plugin.zonedSchedule(
    id: stableId(r.key),
    title: l10n.notifAppName,
    body: built.body,
    scheduledDate: scheduledDate,
    notificationDetails: built.details,
    androidScheduleMode: scheduleMode,
    payload: built.payload,
  );
}

/// Cancels a previously scheduled or active reminder by its deterministic key.
Future<void> cancelReminderByKey(String key) async {
  await plugin.cancel(id: stableId(key));
}

/// Abstraction over notification delivery/scheduling for unit testing.
abstract class ReminderScheduler {
  Future<void> schedule(PlannedReminder r, AppLocalizations l10n);
  Future<void> showNow(PlannedReminder r, AppLocalizations l10n);
  Future<void> cancelKey(String key);
  Future<void> cancelLegacyWork();
  Future<List<ActiveNotification>> activeNotifications();
  Future<void> cancelId(int id);
}

class PluginReminderScheduler implements ReminderScheduler {
  const PluginReminderScheduler();

  @override
  Future<void> schedule(PlannedReminder r, AppLocalizations l10n) =>
      scheduleReminder(r, l10n);

  @override
  Future<void> showNow(PlannedReminder r, AppLocalizations l10n) =>
      showReminder(r, l10n);

  @override
  Future<void> cancelKey(String key) => cancelReminderByKey(key);

  @override
  Future<void> cancelLegacyWork() async {}

  @override
  Future<List<ActiveNotification>> activeNotifications() =>
      plugin.getActiveNotifications();

  @override
  Future<void> cancelId(int id) => plugin.cancel(id: id);
}

class NotificationRouter {
  NotificationRouter._();

  static final instance = NotificationRouter._();

  GoRouter? router;
  Reader? read;
  String? pendingRoute;

  void attach(GoRouter r, Reader reader) {
    router = r;
    read = reader;
    final pending = pendingRoute;
    if (pending != null) {
      pendingRoute = null;
      r.go(pending);
    }
  }

  void handle(NotificationResponse resp) {
    final raw = resp.payload;
    if (raw == null || raw.isEmpty) return;
    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    if (resp.actionId == null || resp.actionId == 'open') {
      final route = data['route'] as String?;
      if (route == null || route.isEmpty) return;
      if (router != null) {
        router!.go(route);
      } else {
        pendingRoute = route;
      }
      return;
    }

    final r = read;
    if (r != null) {
      unawaited(handleNotificationAction(r, resp));
    }
  }
}

AppLocalizations enLocalizations() => lookupAppLocalizations(const Locale('en'));
