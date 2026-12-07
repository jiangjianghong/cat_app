import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/models/record_type.dart';
import '../features/account/account_page.dart';
import '../features/account/auth_page.dart';
import '../features/account/cat_sharing_page.dart';
import '../features/cat/cat_editor_page.dart';
import '../features/cat/cat_profile_page.dart';
import '../features/detail/record_type_detail_page.dart';
import '../features/home/home_page.dart';
import '../features/reminders/reminders_page.dart';
import '../features/settings/backup_section.dart';
import '../features/settings/settings_page.dart';

final routerProvider = Provider<GoRouter>((Ref ref) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const HomePage()),
      GoRoute(
        path: '/reminders',
        builder: (_, GoRouterState state) =>
            RemindersPage(initialCatId: state.uri.queryParameters['catId']),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) =>
            SettingsPage(backupSectionBuilder: (_) => const BackupSection()),
      ),
      GoRoute(path: '/account', builder: (_, _) => const AccountPage()),
      GoRoute(
        path: '/account/auth',
        builder: (_, GoRouterState state) => AuthPage(
          initialRegister: state.uri.queryParameters['mode'] == 'register',
        ),
      ),
      GoRoute(path: '/cats/new', builder: (_, _) => const CatEditorPage()),
      GoRoute(
        path: '/cats/:catId',
        builder: (_, state) =>
            CatProfilePage(catId: state.pathParameters['catId']!),
      ),
      GoRoute(
        path: '/cats/:catId/edit',
        builder: (_, state) =>
            CatEditorPage(catId: state.pathParameters['catId']!),
      ),
      GoRoute(
        path: '/cats/:catId/sharing',
        builder: (_, state) =>
            CatSharingPage(catId: state.pathParameters['catId']!),
      ),
      GoRoute(
        path: '/cats/:catId/records/:recordType',
        builder: (_, state) {
          final type = RecordType.fromStorageKey(
            state.pathParameters['recordType'] ?? '',
          );
          return type == null
              ? const RouteProblemPage()
              : RecordTypeDetailPage(
                  catId: state.pathParameters['catId']!,
                  type: type,
                );
        },
      ),
    ],
    errorBuilder: (_, _) => const RouteProblemPage(),
  );
  ref.onDispose(router.dispose);
  return router;
});

class RouteProblemPage extends StatelessWidget {
  const RouteProblemPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('页面暂不可用')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.pets_outlined, size: 48),
            const SizedBox(height: 16),
            const Text('这个页面不存在，或记录类型暂不支持'),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => context.go('/'),
              child: const Text('返回首页'),
            ),
          ],
        ),
      ),
    ),
  );
}
