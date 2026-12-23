import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'client_home.dart';
import 'conversations_screen.dart';
import 'lists_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'search_screen.dart';
import 'wallet_screen.dart';
import 'worker_home.dart';

/// Map-first shell: the home map fills the screen and everything else is
/// reached from the side menu, like a ride-hailing app.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  bool? workerMode;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<Session>().user!;
    final isWorker = user.isWorker && (workerMode ?? !user.isClient);
    return Scaffold(
      drawer: _AppDrawer(isWorker: isWorker, onSwitch: () => setState(() => workerMode = !isWorker)),
      body: isWorker ? const WorkerHome() : const ClientHome(),
    );
  }
}

/// Pushes a screen that has no app bar of its own.
void openTitled(BuildContext context, String title, Widget body) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: body,
      ),
    ),
  );
}

class _AppDrawer extends StatelessWidget {
  const _AppDrawer({required this.isWorker, required this.onSwitch});
  final bool isWorker;
  final VoidCallback onSwitch;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final u = s.user!;
    final w = u.worker;
    void go(String title, Widget body) {
      Navigator.pop(context);
      openTitled(context, title, body);
    }

    void push(Widget screen) {
      Navigator.pop(context);
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    }

    return Drawer(
      child: SafeArea(
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(Gap.l),
              child: Row(
                children: [
                  UserAvatar(url: u.avatarUrl, name: u.firstName, radius: 28),
                  const SizedBox(width: Gap.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(u.fullName, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        if (w != null && isWorker) Stars(w.rating, w.ratingCount) else Stars(u.clientRating, u.clientRatingCount),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (isWorker)
              ListTile(
                leading: const Icon(Icons.work_outline),
                title: const Text('Missions'),
                onTap: () => go('Missions', const MissionsScreen()),
              )
            else
              ListTile(
                leading: const Icon(Icons.history),
                title: const Text('Mes jobs'),
                onTap: () => go('Mes jobs', const MyJobsScreen()),
              ),
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('Messages'),
              onTap: () => go('Messages', const ConversationsScreen()),
            ),
            if (u.isWorker)
              ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: const Text('Revenus'),
                onTap: () => push(const WalletScreen()),
              ),
            ListTile(
              leading: Badge(
                isLabelVisible: s.unread > 0,
                label: Text('${s.unread}'),
                child: const Icon(Icons.notifications_outlined),
              ),
              title: const Text('Notifications'),
              onTap: () => push(const NotificationsScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.search),
              title: const Text('Trouver un prestataire'),
              onTap: () => push(const SearchScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Profil'),
              onTap: () => go('Profil', const ProfileScreen()),
            ),
            const Divider(),
            if (u.isWorker && u.isClient)
              ListTile(
                leading: Icon(isWorker ? Icons.person : Icons.handyman),
                title: Text(isWorker ? 'Passer en mode client' : 'Passer en mode worker'),
                onTap: () {
                  Navigator.pop(context);
                  onSwitch();
                },
              ),
            ListTile(leading: const Icon(Icons.logout), title: const Text('Déconnexion'), onTap: s.signOut),
          ],
        ),
      ),
    );
  }
}
