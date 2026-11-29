import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app.dart';
import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../domain/models.dart';
import '../../data/catalog/catalog_screen.dart';
import '../capture/new_inspection_screen.dart';
import '../inspection/inspection_screen.dart';
import '../inspection/status_ui.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _Filter { all, inProgress, review, done, failed }

class _HomeScreenState extends State<HomeScreen> {
  _Filter _filter = _Filter.all;
  Stream<List<Inspection>>? _stream;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream ??= ServicesScope.of(context).backend.watchInspections();
  }

  void _start([ImageSource? source]) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NewInspectionScreen(initialSource: source)));

  void _toggleTheme() {
    final dark = switch (themeMode.value) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    themeMode.value = dark ? ThemeMode.light : ThemeMode.dark;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    // Same breakpoint as the title row: content narrower than 520px.
    final phone = MediaQuery.sizeOf(context).width < 520 + DsSpace.s4 * 2;
    return Scaffold(
      floatingActionButton: phone ? _NewInspectionFab(onPressed: _start) : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      body: SafeArea(
        child: StreamBuilder<List<Inspection>>(
          stream: _stream,
          builder: (context, snap) {
            final all = snap.data ?? const <Inspection>[];
            final review = all.where((i) => i.status == InspectionStatus.reviewReady).toList();
            final done = all.where((i) => i.status == InspectionStatus.reported).toList();
            final failed = all.where((i) => i.status == InspectionStatus.failed).toList();
            final inProgress = all
                .where((i) => i.status != InspectionStatus.reported && i.status != InspectionStatus.failed)
                .toList();
            final findings = all.fold<int>(0, (n, i) => n + (i.detection?.findings.length ?? 0));
            // Cost per currency: rates are never converted, so totals are too.
            final costs = <String, double>{};
            for (final i in all) {
              final e = i.estimate;
              if (e != null) costs[e.currency] = (costs[e.currency] ?? 0) + e.total;
            }
            final shown = switch (_filter) {
              _Filter.all => all,
              _Filter.inProgress => inProgress,
              _Filter.review => review,
              _Filter.done => done,
              _Filter.failed => failed,
            };
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(DsSpace.s4, DsSpace.s4, DsSpace.s4, 0),
                      sliver: SliverToBoxAdapter(child: _NavBar(onTheme: _toggleTheme)),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(DsSpace.s4, DsSpace.s4, DsSpace.s4, phone ? 96 : DsSpace.s4),
                      sliver: SliverList.list(
                        children: [
                          const SizedBox(height: DsSpace.s1),
                          // Title with the primary action beside it. Phones get the
                          // icon-only button so the title keeps its width.
                          LayoutBuilder(
                            builder: (context, box) {
                              final narrow = box.maxWidth < 520;
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'From photo to verified report.',
                                      style: DsText.h2.copyWith(color: c.textStrong),
                                    ),
                                  ),
                                  // Phones use the floating button instead.
                                  if (!narrow) ...[
                                    const SizedBox(width: DsSpace.s4),
                                    DsButton(label: 'New inspection', icon: DsIcons.plus, onPressed: _start),
                                  ],
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: DsSpace.s6),
                          // Where things stand: one coloured card per figure.
                          _StatGrid(
                            cards: [
                              _StatCard(
                                icon: DsIcons.cube,
                                color: DsNeutral.n900,
                                title: 'Inspections',
                                value: _count(all.length, 'inspection'),
                                about: 'Every inspection you have started, in any state.',
                                onShow: () => setState(() => _filter = _Filter.all),
                              ),
                              _StatCard(
                                icon: DsIcons.timer,
                                color: DsAccent.blue,
                                title: 'In progress',
                                value: _count(inProgress.length, 'inspection'),
                                about: 'Started but not reported yet: uploading, detecting, or waiting for review.',
                                onShow: () => setState(() => _filter = _Filter.inProgress),
                              ),
                              _StatCard(
                                icon: DsIcons.check,
                                color: DsAccent.green,
                                title: 'Completed',
                                value: _count(done.length, 'report'),
                                about: 'Inspections with a saved PDF report.',
                                onShow: () => setState(() => _filter = _Filter.done),
                              ),
                              _StatCard(
                                icon: DsIcons.alert,
                                color: DsAccent.red,
                                title: 'Failed',
                                value: _count(failed.length, 'inspection'),
                                about: 'Inspections stopped by an error, such as a rejected photo upload.',
                                onShow: () => setState(() => _filter = _Filter.failed),
                              ),
                              _StatCard(
                                icon: DsIcons.scan,
                                color: DsAccent.orange,
                                title: 'Damage found',
                                value: _count(findings, 'finding'),
                                about: 'Damage findings detected across all inspection photos.',
                              ),
                              _StatCard(
                                icon: DsIcons.calculator,
                                color: DsAccent.purple,
                                title: 'Estimated cost',
                                value: _costText(costs),
                                about: 'Sum of approved estimates. Each currency is totalled separately; nothing is converted.',
                              ),
                            ],
                          ),
                          const SizedBox(height: DsSpace.s8),
                          Wrap(
                            spacing: DsSpace.s2,
                            runSpacing: DsSpace.s2,
                            children: [
                              DsChip(
                                'All',
                                selected: _filter == _Filter.all,
                                onTap: () => setState(() => _filter = _Filter.all),
                              ),
                              DsChip(
                                'In progress',
                                selected: _filter == _Filter.inProgress,
                                onTap: () => setState(() => _filter = _Filter.inProgress),
                              ),
                              DsChip(
                                'To review',
                                selected: _filter == _Filter.review,
                                onTap: () => setState(() => _filter = _Filter.review),
                              ),
                              DsChip(
                                'Reported',
                                selected: _filter == _Filter.done,
                                onTap: () => setState(() => _filter = _Filter.done),
                              ),
                              DsChip(
                                'Failed',
                                selected: _filter == _Filter.failed,
                                onTap: () => setState(() => _filter = _Filter.failed),
                              ),
                            ],
                          ),
                          const SizedBox(height: DsSpace.s3),
                          if (snap.connectionState == ConnectionState.waiting && !snap.hasData)
                            for (var i = 0; i < 3; i++) const _RowSkeleton()
                          else if (snap.hasError)
                            _Empty(icon: DsIcons.alert, title: 'Couldn\'t load inspections', body: '${snap.error}')
                          else if (shown.isEmpty)
                            _Empty(
                              icon: DsIcons.cube,
                              title: all.isEmpty ? 'No inspections yet' : 'Nothing matches',
                              body: all.isEmpty
                                  ? 'Take a photo of an object to start your first inspection.'
                                  : 'Try another filter.',
                            )
                          else
                            for (final i in shown) _InspectionRow(inspection: i),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// "1 inspection", "3 inspections".
String _count(int n, String noun) => '$n ${n == 1 ? noun : '${noun}s'}';

/// "Rp12,500,000", or the largest currency plus "+1 more" when mixed.
String _costText(Map<String, double> costs) {
  if (costs.isEmpty) return 'No estimates yet';
  final sorted = costs.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final first = Fmt.money(sorted.first.value, sorted.first.key);
  return sorted.length == 1 ? first : '$first +${sorted.length - 1} more';
}

/// Three columns on wide screens, two on phones.
class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.cards});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth < 520 ? 2 : 3;
      const gap = DsSpace.s3;
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final c in cards) SizedBox(width: width, child: c)],
      );
    },
  );
}

/// Coloured figure card: icon top left, a "more" button top right, then the
/// title and its value at the bottom. Radius lg and sh-2 from the brandkit.
class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.about,
    this.onShow,
  });

  final DsIcons icon;
  final Color color;
  final String title;
  final String value;

  /// How the figure is counted, shown from the "more" button.
  final String about;

  /// Filters the list below to the inspections behind this figure.
  final VoidCallback? onShow;

  void _more(BuildContext context) => DsSheet.show<void>(
    context,
    title: title,
    confirmLabel: onShow == null ? null : 'Show in list',
    cancelLabel: 'Close',
    onConfirm: onShow == null
        ? null
        : () {
            Navigator.of(context).pop();
            onShow!();
          },
    body: (context) => Text(about, style: DsText.body),
  );

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(DsRadius.lg),
      shadowColor: const Color(0x22000000),
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(DsRadius.lg),
        onTap: onShow ?? () => _more(context),
        child: SizedBox(
          height: 140,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(DsSpace.s4, DsSpace.s4, DsSpace.s3, DsSpace.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DsIcon(icon, color: Colors.white, size: 32, strokeWidth: 1.8),
                    const Spacer(),
                    Tooltip(
                      message: 'About $title',
                      child: Material(
                        color: Colors.white.withValues(alpha: .18),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _more(context),
                          child: const SizedBox.square(
                            dimension: 32,
                            child: Center(
                              child: Text(
                                '•••',
                                style: TextStyle(color: Colors.white, fontSize: 10, letterSpacing: 1, height: 1),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DsText.bodyStrong.copyWith(color: Colors.white, height: 1.2),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DsText.small.copyWith(color: Colors.white.withValues(alpha: .78)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating "+" for phones, bottom right: brandkit primary colour, round,
/// lifted with sh-3. Extra bottom room on the web keeps it clear of mobile
/// browser toolbars that overlap the page.
class _NewInspectionFab extends StatelessWidget {
  const _NewInspectionFab({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final bottom = MediaQuery.viewPaddingOf(context).bottom + (kIsWeb ? DsSpace.s4 : 0);
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Tooltip(
        message: 'New inspection',
        child: Semantics(
          button: true,
          label: 'New inspection',
          excludeSemantics: true,
          child: DecoratedBox(
            decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: DsShadow.sh3),
            child: Material(
              color: c.primary,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onPressed,
                child: SizedBox.square(
                  dimension: 56,
                  child: Center(child: DsIcon(DsIcons.plus, color: c.onPrimary, size: 26)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.onTheme});
  final VoidCallback onTheme;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: DsSpace.s4),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(DsRadius.lg),
      ),
      child: Row(
        children: [
          const DsLogo(),
          const Spacer(),
          DsIconButton(
            icon: DsIcons.book,
            tooltip: 'Manage inspection catalog',
            size: DsButtonSize.sm,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CatalogScreen())),
          ),
          const SizedBox(width: DsSpace.s2),
          DsIconButton(
            icon: Theme.of(context).brightness == Brightness.dark ? DsIcons.sun : DsIcons.moon,
            tooltip: 'Toggle theme',
            size: DsButtonSize.sm,
            onPressed: onTheme,
          ),
          if (ServicesScope.of(context).auth?.user != null) ...[
            const SizedBox(width: DsSpace.s2),
            DsIconButton(
              icon: DsIcons.user,
              tooltip: 'Account',
              size: DsButtonSize.sm,
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                useSafeArea: true,
                builder: (_) => _AccountSheet(services: ServicesScope.of(context)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Who is signed in, and a way out.
class _AccountSheet extends StatefulWidget {
  const _AccountSheet({required this.services});
  final AppServices services;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  bool _busy = false;
  bool _sent = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final user = widget.services.auth?.user;
    final name = user?.displayName?.trim();
    final email = user?.email ?? '';
    final google = user?.providerData.any((p) => p.providerId == 'google.com') ?? false;
    return Padding(
      padding: const EdgeInsets.all(DsSpace.s6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              DsAvatar(icon: DsIcons.user, color: DsAccent.blue, size: 48),
              const SizedBox(width: DsSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name == null || name.isEmpty ? 'Inspector' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DsText.bodyStrong.copyWith(color: c.textStrong),
                    ),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                    ),
                  ],
                ),
              ),
              if (google) const DsBadge('Google'),
            ],
          ),
          if (user != null && !user.emailVerified && !google) ...[
            const SizedBox(height: DsSpace.s4),
            DsButton(
              label: _sent ? 'Verification email sent' : 'Resend verification email',
              icon: DsIcons.mail,
              variant: DsButtonVariant.secondary,
              block: true,
              onPressed: _sent
                  ? null
                  : () async {
                      await user.sendEmailVerification();
                      if (mounted) setState(() => _sent = true);
                    },
            ),
          ],
          const SizedBox(height: DsSpace.s4),
          DsButton(
            label: 'Sign out',
            icon: DsIcons.logout,
            variant: DsButtonVariant.danger,
            block: true,
            loading: _busy,
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    Navigator.of(context).pop();
                    await widget.services.signOut();
                  },
          ),
        ],
      ),
    );
  }
}

class _InspectionRow extends StatelessWidget {
  const _InspectionRow({required this.inspection});
  final Inspection inspection;

  @override
  Widget build(BuildContext context) {
    final i = inspection;
    final f = i.review?.items.firstOrNull?.type ?? i.primaryFinding?.type;
    return DsListRow(
      leading: DsAvatar(
        icon: f == null ? DsIcons.cube : DsIcons.scan,
        color: f?.color ?? context.ds.surface2,
        foreground: f == null ? context.ds.textStrong : Colors.white,
        square: true,
      ),
      title: i.objectName,
      subtitle: [
        if (f != null) f.label,
        if (i.photoCount > 1) '${i.photoCount} photos',
        if (i.location.isNotEmpty) i.location,
        Fmt.ago(i.createdAt),
      ].join(' · '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          i.status.badge(),
          if (i.estimate != null) ...[
            const SizedBox(height: 4),
            Text(
              Fmt.money(i.estimate!.total, i.estimate!.currency),
              style: DsText.small.copyWith(color: context.ds.textStrong, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
      onTap: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => InspectionScreen(inspectionId: i.id))),
    );
  }
}

class _RowSkeleton extends StatelessWidget {
  const _RowSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(DsSpace.s3),
    child: Row(
      children: [
        DsSkeleton(width: 40, height: 40, radius: DsRadius.md),
        SizedBox(width: DsSpace.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(widthFactor: .7, child: DsSkeleton()),
              SizedBox(height: 6),
              FractionallySizedBox(widthFactor: .45, child: DsSkeleton(height: 10)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.body});
  final DsIcons icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpace.s10),
      child: Column(
        children: [
          DsAvatar(icon: icon, color: c.surface, foreground: c.textStrong, size: 56),
          const SizedBox(height: DsSpace.s3),
          Text(title, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
          const SizedBox(height: DsSpace.s1),
          Text(
            body,
            textAlign: TextAlign.center,
            style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
          ),
        ],
      ),
    );
  }
}
