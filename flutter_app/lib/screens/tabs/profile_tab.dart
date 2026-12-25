import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../../services/app_lock.dart';
import '../../services/gps_tracker.dart';
import '../../services/share_app.dart';
import '../../services/updater_service.dart';
import '../../state/account.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/motion.dart';
import '../../widgets/profile_header.dart';
import '../app_lock_screen.dart';
import '../garage_screens.dart';
import '../language_screen.dart';
import '../profile_screen.dart';
import '../ride_actions.dart';
import '../search_screen.dart';
import '../updates_screen.dart';
import '../../guide/guide.dart';
import '../../widgets/words.dart';
import '../../l10n/tongue.dart';
import '../records_check_screens.dart';
import '../account_screens.dart';
import '../../services/ai_consent.dart';
import '../../layout.dart';
import '../admin/admin_screen.dart';
import '../plan_screens.dart';
import '../../services/home_widget.dart';
import '../about_screen.dart';
import '../approvals_screen.dart';
import '../crash_help.dart';
import '../delete_screen.dart';
import '../legal_screen.dart';
import '../report_screen.dart';
import '../people.dart';

/// The person first, then their bike and papers, then the app's settings.
class ProfileTab extends StatefulWidget {
  final BikeStore store;
  final Account account;
  final RideActions actions;
  final ValueChanged<int> goTo;
  final GpsTracker gps;
  final UpdaterService updater;

  /// Shows what is new, place by place.
  final VoidCallback onGuide;
  final ValueNotifier<ThemeMode> themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final VoidCallback onLogout;
  final VoidCallback? onFresh;
  final ScrollController scroll;

  const ProfileTab({
    super.key,
    required this.store,
    required this.account,
    required this.actions,
    required this.goTo,
    required this.gps,
    required this.updater,
    required this.onGuide,
    required this.themeMode,
    required this.onThemeChanged,
    required this.onLogout,
    this.onFresh,
    required this.scroll,
  });

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  bool _uploading = false;

  /// The dark top has scrolled away from under the status bar.
  bool _past = false;

  BikeStore get store => widget.store;
  Account get account => widget.account;
  RideActions get actions => widget.actions;
  UpdaterService get updater => widget.updater;
  ValueNotifier<ThemeMode> get themeMode => widget.themeMode;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_scrolled);
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_scrolled);
    super.dispose();
  }

  void _scrolled() {
    final past = widget.scroll.hasClients && widget.scroll.offset > 170;
    if (past != _past) setState(() => _past = past);
  }

  static const _themes = {
    ThemeMode.light: 'Light',
    ThemeMode.dark: 'Dark',
    ThemeMode.system: 'Same as phone',
  };

  void _delete() => pushPage(
      context,
      'Delete my data',
      DeleteScreen(
          store: store,
          account: account,
          onFresh: widget.onFresh ?? store.refresh,
          onGone: widget.onLogout));

  Future<void> _syncNow(BuildContext context) async {
    await store.sync.flush(force: true);
    await store.refresh();
    if (!context.mounted) return;
    final left = store.sync.pendingCount;
    final offline = !store.online;
    showSnack(
        context,
        offline
            ? 'You are offline. Entries stay safe on this phone.'
            : left == 0
                ? 'Everything is synced'
                : '$left still waiting to sync',
        error: offline || left > 0);
  }

  Future<void> _signOut(BuildContext context) async {
    await store.sync.flush(force: true);
    if (!context.mounted) return;
    final waiting = store.sync.pendingCount;
    if (await confirmDialog(context,
        title: 'Sign out?',
        message: waiting > 0
            ? '$waiting entries on this phone have not synced. They stay locked on this phone and are sent when you sign in here again.'
            : 'Your data stays in your account. You can sign in again any time.',
        action: 'Sign out',
        destructive: true)) {
      widget.onLogout();
    }
  }

  void _details() => pushPage(
      context, 'My details', ProfileScreen(account: account, store: store));

  /// The reminder of [kind] that comes first, as a few words.
  String? _next(String kind) {
    for (final a in store.bikeAlerts.cast<Map>()) {
      if (a['kind'] != kind) continue;
      final km = a['km_left'] as num?, days = a['days_left'] as num?;
      if ((km ?? 1) <= 0 || (days ?? 1) < 0) return 'Overdue';
      if (km != null) return '${km.round()} km left';
      if (days == 0) return 'Today';
      if (days != null) return '$days ${days == 1 ? 'day' : 'days'} left';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          store,
          store.sync,
          store.status,
          account,
          updater,
          themeMode,
          widget.gps,
          AppLock.enabled,
          AppLock.after,
          store.plans,
        ]),
        builder: (context, _) {
          final p = context.palette;
          final pad = MediaQuery.paddingOf(context);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: _past && !p.isDark
                ? SystemUiOverlayStyle.dark
                : SystemUiOverlayStyle.light,
            child: Scaffold(
              body: Stack(children: [
                CustomScrollView(
                  controller: widget.scroll,
                  physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics()),
                  slivers: [
                    CupertinoSliverRefreshControl(onRefresh: store.refresh),
                    SliverToBoxAdapter(
                      child: _beside(
                          ProfileHeader(
                            account: account,
                            store: store,
                            photo: (size) =>
                                Avatar(account: account, size: size),
                            busy: _uploading,
                            onPhoto: () => changePhoto(
                                context,
                                account,
                                (busy) => mounted
                                    ? setState(() => _uploading = busy)
                                    : null),
                            onDetails: _details,
                            onSearch: () => openSearch(context,
                                store: store,
                                actions: actions,
                                account: account,
                                goTo: widget.goTo),
                          ),
                          [
                            for (final (i, c) in _body(context).indexed)
                              Reveal(index: i + 2, child: c)
                          ]),
                    ),
                    SliverToBoxAdapter(
                        child: SizedBox(height: pad.bottom + 20)),
                  ],
                ),
                // Keeps the clock readable over the lists.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: pad.top,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: _past ? 1 : 0,
                      child: ColoredBox(color: p.bg.withValues(alpha: .94)),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      );

  /// Under the photo, or next to it where there is room.
  Widget _beside(Widget header, List<Widget> rows) {
    final room = Room.of(context);
    final list =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
    if (!room.two) {
      final side = room.side(Room.page);
      return Column(children: [
        header,
        Padding(padding: EdgeInsets.fromLTRB(side, 10, side, 0), child: list),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: header),
      Expanded(
          child: Padding(
              padding: EdgeInsets.fromLTRB(
                  4, MediaQuery.paddingOf(context).top + 12, 16, 0),
              child: list)),
    ]);
  }

  List<Widget> _body(BuildContext context) {
    final p = context.palette;
    final known = store.isLoaded(DataSection.garage);
    final bikes = store.bikes.length;
    final docs = store.docs.where((d) => d['is_current'] == 1).length;
    final services =
        store.services.where((x) => x['status'] != 'completed').length;
    final waiting = store.sync.pendingCount;
    final riding = actions.recordingHere;
    final update = updater.availableUpdate;
    return [
      Row(children: [
        for (final (i, t) in [
          (
            icon: Icons.two_wheeler_rounded,
            title: 'Vehicles',
            value: '$bikes ${bikes == 1 ? 'bike' : 'bikes'}',
            page: VehiclesScreen(store: store) as Widget
          ),
          (
            icon: CupertinoIcons.doc_text,
            title: 'Documents',
            value: _next('document') ?? (known ? '$docs saved' : ' '),
            page: DocumentsScreen(store: store)
          ),
          (
            icon: CupertinoIcons.wrench,
            title: 'Service',
            value: _next('service') ?? (known ? '$services planned' : ' '),
            page: ServicesScreen(store: store)
          ),
          (
            icon: CupertinoIcons.cube_box,
            title: 'Saved',
            value: known
                ? '${store.items.length + store.vendors.length} names'
                : ' ',
            page: SavedListsScreen(store: store)
          ),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 9),
          Expanded(
            child: GarageTile(
                icon: t.icon,
                title: t.title,
                value: t.value,
                onTap: () => pushPage(context, t.title, t.page)),
          ),
        ],
      ]),
      const SizedBox(height: 14),
      if (store.bike != null)
        Section(children: [
          GuideTarget(
              id: 'row_people',
              child: RowTile(
                  icon: CupertinoIcons.person_2,
                  title: 'People',
                  subtitle: 'Who else uses it, each with their own account',
                  chevron: true,
                  onTap: () =>
                      pushPage(context, 'People', PeopleScreen(store: store)))),
          GuideTarget(
              id: 'row_help',
              child: RowTile(
                  icon: CupertinoIcons.heart,
                  title: 'Help after a crash',
                  subtitle: 'Your family is called and gets the place',
                  chevron: true,
                  onTap: () => pushPage(
                      context,
                      'Help after a crash',
                      CrashHelpScreen(
                          api: store.api,
                          name: '${account['first_name'] ?? ''}')))),
        ]),
      if (store.plans.worthShowing)
        Section(children: [
          RowTile(
              icon: CupertinoIcons.star,
              title: 'My plan',
              value: store.plans.current == null
                  ? store.plans.trial != null
                      ? 'Try it free'
                      : 'None'
                  : own('${store.plans.current!['name']}'),
              chevron: true,
              onTap: () => pushPage(
                  context, 'My plan', MyPlanScreen(plans: store.plans))),
        ]),
      Section(children: [
        RowTile(
            icon: CupertinoIcons.moon,
            title: 'Appearance',
            value: _themes[themeMode.value],
            chevron: true,
            onTap: () => pushPage(
                context,
                'Appearance',
                ChoicePage<ThemeMode>(
                    title: 'Appearance',
                    options: _themes,
                    value: themeMode.value,
                    onChanged: widget.onThemeChanged))),
        RowTile(
            icon: CupertinoIcons.globe,
            title: 'Language',
            value: own(Tongue.now.own),
            chevron: true,
            onTap: () => pushPage(context, 'Language', const LanguageScreen())),
        RowTile(
            icon: CupertinoIcons.square_grid_2x2,
            title: 'Widget for the home screen',
            chevron: true,
            onTap: () async {
              if (!await HomeWidget.offer() && context.mounted) {
                showSnack(context,
                    'Hold an empty place on your home screen, choose Widgets, then My Bike.');
              }
            }),
        RowTile(
            icon: CupertinoIcons.lock,
            title: 'App lock',
            value: AppLockScreen.summary,
            chevron: true,
            onTap: () => pushPage(context, 'App lock', const AppLockScreen())),
        GuideTarget(
            id: 'row_phones',
            child: RowTile(
                icon: CupertinoIcons.device_phone_portrait,
                title: 'Signed-in phones',
                chevron: true,
                onTap: () => pushPage(
                    context,
                    'Signed-in phones',
                    DevicesScreen(
                        api: store.api, onSignedOut: widget.onLogout)))),
        RowTile(
            icon: CupertinoIcons.sparkles,
            title: 'Use Claude AI',
            subtitle: 'Reads bills and papers, answers as Sufi',
            trailing: FutureBuilder(
                future: AiConsent.get(),
                builder: (context, ok) => CupertinoSwitch(
                    value: ok.data == true,
                    activeTrackColor: BikeColors.activeGreen,
                    onChanged: (v) async {
                      await AiConsent.set(v, store.api);
                      if (mounted) setState(() {});
                    }))),
      ]),
      Section(children: [
        GuideTarget(
            id: 'row_updates',
            child: RowTile(
                icon: CupertinoIcons.arrow_down_circle,
                title: 'App updates',
                value: updater.state == UpdaterState.downloading
                    ? '${(updater.downloadProgress * 100).round()}%'
                    : update?.versionName,
                badge: update != null,
                chevron: true,
                onTap: () => pushPage(context, 'Updates',
                    UpdatesScreen(updater: updater, actions: actions)))),
        GuideTarget(
            id: 'row_share',
            child: RowTile(
                icon: CupertinoIcons.share,
                title: 'Share My Bike',
                chevron: true,
                onTap: () => shareMyBike(context, store.api.baseUrl))),
        GuideTarget(
            id: 'row_about',
            child: RowTile(
                icon: CupertinoIcons.book,
                title: 'About My Bike',
                subtitle: 'How everything works, step by step, also to print',
                chevron: true,
                onTap: () =>
                    pushPage(context, 'About My Bike', const AboutScreen()))),
        GuideTarget(
            id: 'row_report',
            child: RowTile(
                icon: CupertinoIcons.chat_bubble_text,
                title: 'Report a problem',
                subtitle: 'Or say what you would like',
                chevron: true,
                onTap: () => pushPage(
                    context, 'Report a problem', ReportScreen(store: store)))),
        GuideTarget(
            id: 'row_guide',
            child: RowTile(
                icon: CupertinoIcons.sparkles,
                title: 'What is new',
                chevron: true,
                onTap: widget.onGuide)),
        RowTile(
            icon: CupertinoIcons.arrow_2_circlepath,
            title: 'Sync now',
            value: waiting > 0
                ? '$waiting waiting'
                : store.online
                    ? 'Synced'
                    : 'Offline',
            onTap: () => _syncNow(context)),
        if (waiting > 0)
          RowTile(
              icon: CupertinoIcons.tray,
              title: 'Waiting to sync',
              value: '$waiting',
              badge: store.sync.attentionCount > 0,
              chevron: true,
              onTap: () => pushPage(
                  context, 'Waiting to sync', WaitingScreen(store: store))),
        GuideTarget(
            id: 'row_double',
            child: RowTile(
                icon: CupertinoIcons.doc_on_doc,
                title: 'Find double entries',
                chevron: true,
                onTap: () => pushPage(context, 'Find double entries',
                    DoubleEntriesScreen(store: store)))),
        GuideTarget(
            id: 'row_backup',
            child: RowTile(
                icon: CupertinoIcons.square_arrow_up,
                title: 'Backup and restore',
                chevron: true,
                onTap: () => pushPage(context, 'Backup and restore',
                    BackupScreen(store: store)))),
        GuideTarget(
            id: 'row_delete',
            child: RowTile(
                icon: CupertinoIcons.trash,
                title: 'Delete my data',
                subtitle: 'Start afresh, or delete your account',
                chevron: true,
                onTap: _delete)),
        GuideTarget(
            id: 'row_approvals',
            child: RowTile(
                icon: CupertinoIcons.checkmark_seal,
                title: 'My approvals',
                subtitle: 'What you agreed to, and taking it back',
                chevron: true,
                onTap: () => pushPage(context, 'My approvals',
                    ApprovalsScreen(api: store.api, onDelete: _delete)))),
        GuideTarget(
            id: 'row_legal',
            child: RowTile(
                icon: CupertinoIcons.shield,
                title: 'Privacy and terms',
                chevron: true,
                onTap: () => pushPage(
                    context, 'Privacy and terms', const LegalScreen()))),
      ]),
      if (account.isAdmin)
        Section(
          footer: 'Only you see this.',
          children: [
            GuideTarget(
                id: 'row_admin',
                child: RowTile(
                    icon: CupertinoIcons.gauge,
                    title: 'Admin',
                    subtitle: 'Costs, plans, people and keys',
                    chevron: true,
                    onTap: () => pushPage(
                        context,
                        'Admin',
                        AdminScreen(
                            api: store.api,
                            account: account,
                            bikeId: store.bikeId)))),
          ],
        ),
      Section(
        footer: riding ? 'End the trip before you sign out.' : null,
        children: [
          RowTile(
              title: 'Sign out',
              destructive: !riding,
              onTap: riding ? null : () => _signOut(context)),
        ],
      ),
      Text(
          'My Bike ${updater.installedVersionName} (${updater.installedVersionCode})',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: Type.caption, color: p.muted)),
    ];
  }
}
