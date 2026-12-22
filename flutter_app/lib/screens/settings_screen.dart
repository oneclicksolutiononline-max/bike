import 'package:flutter/material.dart';
import '../api_client.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import '../services/sync_engine.dart';
import '../services/updater_service.dart';
import '../theme.dart';
import 'ai_assistant_screen.dart';
import 'api_integrations_screen.dart';
import 'updates_sheet.dart';

/// Premium organized Settings hub with all 13 sections in Marathi & English.
class SettingsScreen extends StatelessWidget {
  final BikeApi api;
  final SyncEngine sync;
  final UpdaterService updater;
  final String? bikeId;
  final String lang;
  final ThemeMode themeMode;
  final bool isRideActive;
  final ValueChanged<String> onLangChanged;
  final ValueChanged<ThemeMode> onThemeChanged;
  final VoidCallback onManageVehicles;
  final VoidCallback onExportBackup;
  final VoidCallback onLogout;

  const SettingsScreen({
    super.key,
    required this.api,
    required this.sync,
    required this.updater,
    this.bikeId,
    required this.lang,
    required this.themeMode,
    required this.isRideActive,
    required this.onLangChanged,
    required this.onThemeChanged,
    required this.onManageVehicles,
    required this.onExportBackup,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
          title: Text(l.settingsTitle,
              style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
        children: [
          _Section(
            children: [
              _Tile(
                  icon: Icons.person_outline_rounded,
                  title: l.secMyProfile,
                  subtitle: l.ownerPinProtected,
                  onTap: () {}),
              _Tile(
                  icon: Icons.two_wheeler_outlined,
                  title: l.secMyVehicles,
                  subtitle: lang == 'mr'
                      ? 'बाईक, मीटर मोड, मायलेज'
                      : 'Bikes, distance mode, mileage',
                  onTap: onManageVehicles),
            ],
          ),
          const SizedBox(height: 12),
          _Section(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Icon(Icons.translate_rounded,
                          color: BikeColors.primary),
                      const SizedBox(width: 10),
                      Text(l.secLanguage,
                          style: const TextStyle(fontWeight: FontWeight.w700))
                    ]),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'mr', label: Text('मराठी')),
                        ButtonSegment(value: 'en', label: Text('English')),
                      ],
                      selected: {lang},
                      onSelectionChanged: (v) => onLangChanged(v.first),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Icon(Icons.palette_outlined,
                          color: BikeColors.primary),
                      const SizedBox(width: 10),
                      Text(l.secAppearance,
                          style: const TextStyle(fontWeight: FontWeight.w700))
                    ]),
                    const SizedBox(height: 10),
                    SegmentedButton<ThemeMode>(
                      segments: [
                        ButtonSegment(
                            value: ThemeMode.light, label: Text(l.themeLight)),
                        ButtonSegment(
                            value: ThemeMode.dark, label: Text(l.themeDark)),
                        ButtonSegment(
                            value: ThemeMode.system,
                            label: Text(l.themeSystem)),
                      ],
                      selected: {themeMode},
                      onSelectionChanged: (v) => onThemeChanged(v.first),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Section(
            children: [
              _Tile(
                  icon: Icons.gps_fixed_rounded,
                  title: l.secGpsTracking,
                  subtitle: lang == 'mr'
                      ? 'फक्त सुरू केलेल्या फेऱ्यांसाठी GPS'
                      : 'Foreground-only ride GPS recording',
                  onTap: () {}),
              _Tile(
                  icon: Icons.map_outlined,
                  title: l.secMapsNav,
                  subtitle: 'Google Maps · TWO_WHEELER',
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => ApiIntegrationsScreen(api: api)))),
              _Tile(
                icon: Icons.auto_awesome_outlined,
                title: l.secAiAssistant,
                subtitle: lang == 'mr'
                    ? 'Claude OCR, आवाज व विश्लेषण'
                    : 'Claude OCR, voice & smart analysis',
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) =>
                            AiAssistantScreen(api: api, bikeId: bikeId))),
              ),
              _Tile(
                icon: Icons.vpn_key_outlined,
                title: l.secApiIntegrations,
                subtitle: lang == 'mr'
                    ? 'एन्क्रिप्टेड API की व्यवस्थापन'
                    : 'Encrypted API key vault',
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ApiIntegrationsScreen(api: api))),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Section(
            children: [
              _Tile(
                  icon: Icons.notifications_none_rounded,
                  title: l.secNotifications,
                  subtitle: lang == 'mr'
                      ? 'सर्व्हिस व कागदपत्रे स्मरणपत्रे'
                      : 'Service & document reminders',
                  onTap: () {}),
              _Tile(
                  icon: Icons.backup_outlined,
                  title: l.secBackupRestore,
                  subtitle: '${sync.pendingCount} ${l.pendingCountLabel}',
                  onTap: onExportBackup),
              _Tile(
                  icon: Icons.shield_outlined,
                  title: l.secPrivacySecurity,
                  subtitle: lang == 'mr'
                      ? 'PIN, फिंगरप्रिंट आणि खाजगी ट्रॅक'
                      : 'PIN, biometric & private GPS traces',
                  onTap: () {}),
            ],
          ),
          const SizedBox(height: 12),
          AppUpdatesCard(
              updater: updater,
              s: AppStrings(lang),
              isRideActive: isRideActive),
          const SizedBox(height: 12),
          _Section(
            children: [
              _Tile(
                icon: Icons.info_outline_rounded,
                title: l.secAboutApp,
                subtitle:
                    'My Bike v${updater.installedVersionName} (${updater.installedVersionCode})',
                onTap: () {},
              ),
            ],
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: isRideActive ? null : onLogout,
            icon: const Icon(Icons.logout_rounded),
            label: Text(isRideActive ? l.endRideBeforeLogout : l.logout),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final List<Widget> children;
  const _Section({required this.children});

  @override
  Widget build(BuildContext context) => Card(child: Column(children: children));
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _Tile(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.onTap});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: BikeColors.primary),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12.5)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      );
}
