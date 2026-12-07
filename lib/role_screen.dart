import 'package:flutter/material.dart';

import 'driver_screen.dart';
import 'passenger_screen.dart';
import 'ride_service.dart';

/// Выбор: войти как пассажир или как водитель.
class RoleScreen extends StatelessWidget {
  const RoleScreen({super.key});

  Future<void> _pick(BuildContext context, String role, Widget screen) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  try {
    await RideService.saveRole(role);
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Не удалось сохранить роль: $e')),
    );
    return;
  }
  navigator.push(MaterialPageRoute(builder: (_) => screen));
}

  @override
  Widget build(BuildContext context) {
    final email = sb.auth.currentUser?.email ?? '';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Такси'),
        actions: [
          IconButton(
            tooltip: 'Выйти',
            onPressed: () => sb.auth.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(email, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 16),
            const Text('Войти как',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            _RoleCard(
              icon: Icons.person,
              title: 'Пассажир',
              subtitle: 'Заказать поездку',
              onTap: () => _pick(context, 'passenger', const PassengerScreen()),
            ),
            const SizedBox(height: 12),
            _RoleCard(
              icon: Icons.local_taxi,
              title: 'Водитель',
              subtitle: 'Принимать заказы',
              onTap: () => _pick(context, 'driver', const DriverScreen()),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(icon, size: 44),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  Text(subtitle),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
