import 'package:flutter/material.dart';

import '../auth/auth_controller.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final user = auth.user;
    return Scaffold(
      appBar: AppBar(title: const Text('Beranda')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 40,
                backgroundImage: user?.pictureUrl != null
                    ? NetworkImage(user!.pictureUrl!)
                    : null,
                child: user?.pictureUrl == null
                    ? const Icon(Icons.person, size: 40)
                    : null,
              ),
              const SizedBox(height: 16),
              Text(user?.name ?? '(tanpa nama)',
                  style: Theme.of(context).textTheme.titleLarge),
              Text(user?.email ?? ''),
              if (auth.message != null) ...[
                const SizedBox(height: 12),
                Text(auth.message!, textAlign: TextAlign.center),
              ],
              const SizedBox(height: 32),
              OutlinedButton.icon(
                onPressed: auth.busy ? null : auth.logout,
                icon: const Icon(Icons.logout),
                label: const Text('Keluar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
