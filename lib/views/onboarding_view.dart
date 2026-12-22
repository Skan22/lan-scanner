import 'package:material_ui/material_ui.dart';

import '../main.dart';

/// First launch: say what the app does and why it asks for notifications.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key, required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  // Scrolls when the phone uses very large text.
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const CircleAvatar(
                          radius: 40,
                          backgroundColor: indigo,
                          child: Icon(Icons.radar, size: 44, color: Colors.white),
                        ),
                        const SizedBox(height: 24),
                        Text('Who is on my network?', style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 24),
                        const _Point(Icons.wifi_find, 'Finds every device connected to your Wi-Fi.'),
                        const _Point(Icons.lock_outline, 'No account, no cloud. Everything stays on this phone.'),
                        const _Point(Icons.notifications_active_outlined,
                            'Warns you when a new device joins. Android will ask you to allow notifications.'),
                        const _Point(Icons.location_on_outlined,
                            'Android also asks for Location: only to read your Wi-Fi name. Your position is never read.'),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onStart,
                  icon: const Icon(Icons.search),
                  label: const Text('Start my first scan'),
                  style: FilledButton.styleFrom(
                    backgroundColor: indigo,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16))),
        ],
      ),
    );
  }
}
