import 'package:flutter/material.dart';

import '../theme.dart';

/// A map (or any background) with floating buttons on top and a white
/// sheet at the bottom — the layout of every main screen.
class MapSheetLayout extends StatelessWidget {
  const MapSheetLayout({
    super.key,
    required this.background,
    required this.sheet,
    this.topLeft,
    this.topCenter,
    this.topRight,
    this.aboveSheet,
    this.maxSheetFraction = 0.72,
  });

  final Widget background;
  final Widget sheet;
  final Widget? topLeft;
  final Widget? topCenter;
  final Widget? topRight;

  /// Floats just above the sheet (a request card, a locate button).
  final Widget? aboveSheet;
  final double maxSheetFraction;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: background),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Gap.m),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                topLeft ?? const SizedBox(width: 48),
                // heightFactor 1 keeps the pill at the top instead of centring it on the screen.
                Expanded(
                  child: Align(alignment: Alignment.topCenter, heightFactor: 1, child: topCenter),
                ),
                topRight ?? const SizedBox(width: 48),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?aboveSheet,
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * maxSheetFraction),
                child: SheetPanel(child: sheet),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// White rounded panel with a drag handle.
class SheetPanel extends StatelessWidget {
  const SheetPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      elevation: 12,
      shadowColor: Colors.black38,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: Gap.s, bottom: Gap.xs),
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: scheme.outlineVariant, borderRadius: BorderRadius.circular(2)),
            ),
            Flexible(
              child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.l), child: child),
            ),
          ],
        ),
      ),
    );
  }
}

/// Round white button floating over the map (menu, back, bell, locate).
class FloatingCircleButton extends StatelessWidget {
  const FloatingCircleButton({super.key, required this.icon, required this.onPressed, this.badge = 0, this.tooltip});
  final IconData icon;
  final VoidCallback onPressed;
  final int badge;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: const CircleBorder(),
      elevation: 4,
      shadowColor: Colors.black38,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Badge(isLabelVisible: badge > 0, label: Text('$badge'), child: Icon(icon)),
      ),
    );
  }
}

/// Pill floating over the map (address, workers nearby).
class MapChip extends StatelessWidget {
  const MapChip({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    elevation: 4,
    shadowColor: Colors.black38,
    borderRadius: BorderRadius.circular(Radii.sheet),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: Gap.s),
      child: child,
    ),
  );
}

/// Round action with a caption under it: Appeler, Message, Annuler…
class RoundAction extends StatelessWidget {
  const RoundAction({super.key, required this.icon, required this.label, required this.onPressed, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          onPressed: onPressed,
          iconSize: 26,
          padding: const EdgeInsets.all(Gap.m),
          style: danger ? IconButton.styleFrom(backgroundColor: scheme.errorContainer, foregroundColor: scheme.error) : null,
          icon: Icon(icon),
        ),
        const SizedBox(height: Gap.xs),
        Text(label, style: Theme.of(context).textTheme.labelMedium),
      ],
    );
  }
}

/// Service tile of the home sheet (💻 Tech, 🎨 Design…).
class ServiceTile extends StatelessWidget {
  const ServiceTile({super.key, required this.icon, required this.label, required this.onTap, this.selected = false});
  final String icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.tile),
        onTap: onTap,
        child: Container(
          width: 84,
          height: 84,
          decoration: selected
              ? BoxDecoration(
                  border: Border.all(color: scheme.primary, width: 2),
                  borderRadius: BorderRadius.circular(Radii.tile),
                )
              : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(icon, style: const TextStyle(fontSize: 30)),
              const SizedBox(height: Gap.xs),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Section title inside a sheet.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.subtitle});
  final String text;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.m),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: Gap.xs),
            child: Text(subtitle!, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
      ],
    ),
  );
}
