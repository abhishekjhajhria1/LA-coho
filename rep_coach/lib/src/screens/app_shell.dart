import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../ui/luxe.dart';
import 'community/crew_view.dart';
import 'home_screen.dart';
import 'onboarding_screen.dart';
import 'profile_screen.dart';
import 'progress_screen.dart';
import '../l10n/i18n.dart';

/// Onboarding on first launch, then Train · Crew · Progress · You.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index = Services.of(context).shellTab;
  // Bumped when a tab is re-selected so it can refresh its data.
  final _refresh = List.generate(4, (_) => ValueNotifier(0));

  @override
  void dispose() {
    for (final r in _refresh) {
      r.dispose();
    }
    super.dispose();
  }

  void _select(int i) {
    _refresh[i].value++;
    Services.of(context).shellTab = i;
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final user = Services.of(context).user;
    return ListenableBuilder(
      listenable: user,
      builder: (context, _) {
        if (!user.profile.onboarded) return const OnboardingScreen();
        return Scaffold(
          body: IndexedStack(
            index: _index,
            children: [
              HomeScreen(refresh: _refresh[0], onOpenCrew: () => _select(1)),
              CrewScreen(refresh: _refresh[1]),
              ProgressScreen(refresh: _refresh[2]),
              const ProfileScreen(),
            ],
          ),
          bottomNavigationBar: _LuxeNavBar(
            index: _index,
            onSelect: _select,
            items: [
              (Icons.radio_button_unchecked, Icons.adjust_rounded, t('Train')),
              (Icons.people_outline_rounded, Icons.people_rounded, t('Crew')),
              (
                Icons.show_chart_rounded,
                Icons.show_chart_rounded,
                t('Progress'),
              ),
              (Icons.person_outline_rounded, Icons.person_rounded, t('You')),
            ],
          ),
        );
      },
    );
  }
}

class _LuxeNavBar extends StatelessWidget {
  const _LuxeNavBar({
    required this.index,
    required this.onSelect,
    required this.items,
  });
  final int index;
  final ValueChanged<int> onSelect;
  final List<(IconData, IconData, String)> items;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Luxe.ink,
        border: Border(top: BorderSide(color: Luxe.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              for (final (i, (icon, selectedIcon, label)) in items.indexed)
                Expanded(
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    label: label,
                    child: InkResponse(
                      onTap: () => onSelect(i),
                      radius: 36,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            i == index ? selectedIcon : icon,
                            size: 22,
                            color: i == index ? Luxe.ivory : Luxe.ash,
                          ),
                          const SizedBox(height: 4),
                          ExcludeSemantics(
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.4,
                                color: i == index ? Luxe.ivory : Luxe.ash,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: i == index ? 4 : 0,
                            height: 4,
                            decoration: const BoxDecoration(
                              color: Luxe.gold,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ),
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
