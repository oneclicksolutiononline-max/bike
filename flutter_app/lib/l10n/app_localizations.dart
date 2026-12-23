import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'My Bike'**
  String get appTitle;

  /// No description provided for @tabHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// No description provided for @tabTrips.
  ///
  /// In en, this message translates to:
  /// **'Trips'**
  String get tabTrips;

  /// No description provided for @tabCosts.
  ///
  /// In en, this message translates to:
  /// **'Costs'**
  String get tabCosts;

  /// No description provided for @tabReports.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get tabReports;

  /// No description provided for @tabProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get tabProfile;

  /// No description provided for @startRide.
  ///
  /// In en, this message translates to:
  /// **'Start ride'**
  String get startRide;

  /// No description provided for @resumeRide.
  ///
  /// In en, this message translates to:
  /// **'Resume / View ride'**
  String get resumeRide;

  /// No description provided for @endRide.
  ///
  /// In en, this message translates to:
  /// **'End ride'**
  String get endRide;

  /// No description provided for @pauseRide.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pauseRide;

  /// No description provided for @resume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get resume;

  /// No description provided for @planRoute.
  ///
  /// In en, this message translates to:
  /// **'Plan route'**
  String get planRoute;

  /// No description provided for @addFuel.
  ///
  /// In en, this message translates to:
  /// **'Add fuel'**
  String get addFuel;

  /// No description provided for @addStop.
  ///
  /// In en, this message translates to:
  /// **'Add stop'**
  String get addStop;

  /// No description provided for @addExpense.
  ///
  /// In en, this message translates to:
  /// **'Expense'**
  String get addExpense;

  /// No description provided for @addJob.
  ///
  /// In en, this message translates to:
  /// **'Add job'**
  String get addJob;

  /// No description provided for @offerCalc.
  ///
  /// In en, this message translates to:
  /// **'Offer calculator'**
  String get offerCalc;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @replace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get replace;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @testConnection.
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get testConnection;

  /// No description provided for @enabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get enabled;

  /// No description provided for @disabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get disabled;

  /// No description provided for @gpsOnly.
  ///
  /// In en, this message translates to:
  /// **'GPS only (Meter off)'**
  String get gpsOnly;

  /// No description provided for @odoOnly.
  ///
  /// In en, this message translates to:
  /// **'Odometer only'**
  String get odoOnly;

  /// No description provided for @bothMode.
  ///
  /// In en, this message translates to:
  /// **'Both (GPS + Meter)'**
  String get bothMode;

  /// No description provided for @meterUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Meter unavailable'**
  String get meterUnavailable;

  /// No description provided for @purposePersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get purposePersonal;

  /// No description provided for @purposeRapido.
  ///
  /// In en, this message translates to:
  /// **'Rapido'**
  String get purposeRapido;

  /// No description provided for @purposeOtherWork.
  ///
  /// In en, this message translates to:
  /// **'Other work'**
  String get purposeOtherWork;

  /// No description provided for @savedOnPhone.
  ///
  /// In en, this message translates to:
  /// **'Saved on phone'**
  String get savedOnPhone;

  /// No description provided for @syncPending.
  ///
  /// In en, this message translates to:
  /// **'Sync pending'**
  String get syncPending;

  /// No description provided for @synced.
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get synced;

  /// No description provided for @needsAttention.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get needsAttention;

  /// No description provided for @todayDistance.
  ///
  /// In en, this message translates to:
  /// **'Today\'s distance'**
  String get todayDistance;

  /// No description provided for @estFuelCost.
  ///
  /// In en, this message translates to:
  /// **'Est. fuel cost'**
  String get estFuelCost;

  /// No description provided for @netEarnings.
  ///
  /// In en, this message translates to:
  /// **'Net earnings'**
  String get netEarnings;

  /// No description provided for @mileage.
  ///
  /// In en, this message translates to:
  /// **'Mileage'**
  String get mileage;

  /// No description provided for @setMileage.
  ///
  /// In en, this message translates to:
  /// **'Set mileage'**
  String get setMileage;

  /// No description provided for @setFuelPrice.
  ///
  /// In en, this message translates to:
  /// **'Set fuel price'**
  String get setFuelPrice;

  /// No description provided for @gpsEstimate.
  ///
  /// In en, this message translates to:
  /// **'GPS estimate'**
  String get gpsEstimate;

  /// No description provided for @comingUp.
  ///
  /// In en, this message translates to:
  /// **'Coming up'**
  String get comingUp;

  /// No description provided for @rideActive.
  ///
  /// In en, this message translates to:
  /// **'Ride active'**
  String get rideActive;

  /// No description provided for @ridePaused.
  ///
  /// In en, this message translates to:
  /// **'Ride paused'**
  String get ridePaused;

  /// No description provided for @liveKm.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get liveKm;

  /// No description provided for @elapsedTime.
  ///
  /// In en, this message translates to:
  /// **'Elapsed'**
  String get elapsedTime;

  /// No description provided for @movingTime.
  ///
  /// In en, this message translates to:
  /// **'Moving'**
  String get movingTime;

  /// No description provided for @speed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get speed;

  /// No description provided for @gpsGood.
  ///
  /// In en, this message translates to:
  /// **'GPS good'**
  String get gpsGood;

  /// No description provided for @gpsWeak.
  ///
  /// In en, this message translates to:
  /// **'Weak GPS'**
  String get gpsWeak;

  /// No description provided for @gpsAcquiring.
  ///
  /// In en, this message translates to:
  /// **'Finding GPS'**
  String get gpsAcquiring;

  /// No description provided for @gpsDenied.
  ///
  /// In en, this message translates to:
  /// **'Location denied'**
  String get gpsDenied;

  /// No description provided for @gapWarning.
  ///
  /// In en, this message translates to:
  /// **'GPS gap detected'**
  String get gapWarning;

  /// No description provided for @offlineMode.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get offlineMode;

  /// No description provided for @shortest.
  ///
  /// In en, this message translates to:
  /// **'Shortest'**
  String get shortest;

  /// No description provided for @fastest.
  ///
  /// In en, this message translates to:
  /// **'Fastest'**
  String get fastest;

  /// No description provided for @navigateInMaps.
  ///
  /// In en, this message translates to:
  /// **'Navigate in Google Maps'**
  String get navigateInMaps;

  /// No description provided for @betaWarning.
  ///
  /// In en, this message translates to:
  /// **'Two-wheeler routing is in beta — obey road signs and local rules.'**
  String get betaWarning;

  /// No description provided for @appUpdates.
  ///
  /// In en, this message translates to:
  /// **'App updates'**
  String get appUpdates;

  /// No description provided for @checkNow.
  ///
  /// In en, this message translates to:
  /// **'Check now'**
  String get checkNow;

  /// No description provided for @updateNow.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateNow;

  /// No description provided for @later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get later;

  /// No description provided for @install.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get install;

  /// No description provided for @wifiOnly.
  ///
  /// In en, this message translates to:
  /// **'Download on Wi-Fi only'**
  String get wifiOnly;

  /// No description provided for @upToDate.
  ///
  /// In en, this message translates to:
  /// **'You are up to date'**
  String get upToDate;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @secMyProfile.
  ///
  /// In en, this message translates to:
  /// **'My profile'**
  String get secMyProfile;

  /// No description provided for @secMyVehicles.
  ///
  /// In en, this message translates to:
  /// **'My vehicles'**
  String get secMyVehicles;

  /// No description provided for @secAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get secAppearance;

  /// No description provided for @secGpsTracking.
  ///
  /// In en, this message translates to:
  /// **'GPS & Tracking'**
  String get secGpsTracking;

  /// No description provided for @secMapsNav.
  ///
  /// In en, this message translates to:
  /// **'Maps & Navigation'**
  String get secMapsNav;

  /// No description provided for @secAiAssistant.
  ///
  /// In en, this message translates to:
  /// **'AI Assistant'**
  String get secAiAssistant;

  /// No description provided for @secApiIntegrations.
  ///
  /// In en, this message translates to:
  /// **'API & Integrations'**
  String get secApiIntegrations;

  /// No description provided for @secNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get secNotifications;

  /// No description provided for @secBackupRestore.
  ///
  /// In en, this message translates to:
  /// **'Backup & Restore'**
  String get secBackupRestore;

  /// No description provided for @secPrivacySecurity.
  ///
  /// In en, this message translates to:
  /// **'Privacy & Security'**
  String get secPrivacySecurity;

  /// No description provided for @secAppUpdates.
  ///
  /// In en, this message translates to:
  /// **'App updates'**
  String get secAppUpdates;

  /// No description provided for @secAboutApp.
  ///
  /// In en, this message translates to:
  /// **'About application'**
  String get secAboutApp;

  /// No description provided for @apiVerifyPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Security verification'**
  String get apiVerifyPinTitle;

  /// No description provided for @apiVerifyPinDesc.
  ///
  /// In en, this message translates to:
  /// **'Verify your PIN or biometric before modifying API keys.'**
  String get apiVerifyPinDesc;

  /// No description provided for @apiPendingUpdate.
  ///
  /// In en, this message translates to:
  /// **'Pending update'**
  String get apiPendingUpdate;

  /// No description provided for @apiConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get apiConnected;

  /// No description provided for @apiNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Not configured'**
  String get apiNotConfigured;

  /// No description provided for @apiInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid key'**
  String get apiInvalid;

  /// No description provided for @apiError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get apiError;

  /// No description provided for @apiLastTested.
  ///
  /// In en, this message translates to:
  /// **'Last tested'**
  String get apiLastTested;

  /// No description provided for @apiLastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last updated'**
  String get apiLastUpdated;

  /// No description provided for @apiMonthlyUsage.
  ///
  /// In en, this message translates to:
  /// **'Monthly usage'**
  String get apiMonthlyUsage;

  /// No description provided for @aiAnalyzeExpenses.
  ///
  /// In en, this message translates to:
  /// **'Expense analysis'**
  String get aiAnalyzeExpenses;

  /// No description provided for @aiAnalyzeMileage.
  ///
  /// In en, this message translates to:
  /// **'Mileage analysis'**
  String get aiAnalyzeMileage;

  /// No description provided for @aiAnalyzeProfit.
  ///
  /// In en, this message translates to:
  /// **'Trip profitability'**
  String get aiAnalyzeProfit;

  /// No description provided for @aiAnalyzeMaint.
  ///
  /// In en, this message translates to:
  /// **'Maintenance tips'**
  String get aiAnalyzeMaint;

  /// No description provided for @aiConfirmBeforeSave.
  ///
  /// In en, this message translates to:
  /// **'Always confirm AI-generated entries before saving.'**
  String get aiConfirmBeforeSave;

  /// No description provided for @aiMonthlyLimit.
  ///
  /// In en, this message translates to:
  /// **'Monthly usage limit'**
  String get aiMonthlyLimit;

  /// No description provided for @aiModel.
  ///
  /// In en, this message translates to:
  /// **'AI Model'**
  String get aiModel;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get logout;

  /// No description provided for @endRideBeforeLogout.
  ///
  /// In en, this message translates to:
  /// **'End ride before logging out'**
  String get endRideBeforeLogout;

  /// No description provided for @exportReport.
  ///
  /// In en, this message translates to:
  /// **'Export report'**
  String get exportReport;

  /// No description provided for @exportExcel.
  ///
  /// In en, this message translates to:
  /// **'Export Excel (.xlsx)'**
  String get exportExcel;

  /// No description provided for @exportPdf.
  ///
  /// In en, this message translates to:
  /// **'Print / Save PDF (A4)'**
  String get exportPdf;

  /// No description provided for @allCaughtUp.
  ///
  /// In en, this message translates to:
  /// **'All caught up'**
  String get allCaughtUp;

  /// No description provided for @noTripsYet.
  ///
  /// In en, this message translates to:
  /// **'No trips logged for this month yet.'**
  String get noTripsYet;

  /// No description provided for @addBikeTitle.
  ///
  /// In en, this message translates to:
  /// **'Add your motorcycle'**
  String get addBikeTitle;

  /// No description provided for @addBikeSub.
  ///
  /// In en, this message translates to:
  /// **'Works with GPS only (broken meter), odometer, or both.'**
  String get addBikeSub;

  /// No description provided for @ownerPinProtected.
  ///
  /// In en, this message translates to:
  /// **'Owner · PIN protected'**
  String get ownerPinProtected;

  /// No description provided for @pendingCountLabel.
  ///
  /// In en, this message translates to:
  /// **'pending'**
  String get pendingCountLabel;

  /// No description provided for @savedMsg.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get savedMsg;

  /// No description provided for @savingDots.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get savingDots;

  /// No description provided for @checkingDots.
  ///
  /// In en, this message translates to:
  /// **'Checking...'**
  String get checkingDots;

  /// No description provided for @neverChecked.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get neverChecked;

  /// No description provided for @lastCheckedLabel.
  ///
  /// In en, this message translates to:
  /// **'Last checked'**
  String get lastCheckedLabel;

  /// No description provided for @newVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get newVersionLabel;

  /// No description provided for @buildLabel.
  ///
  /// In en, this message translates to:
  /// **'build'**
  String get buildLabel;

  /// No description provided for @editMonthlyLimit.
  ///
  /// In en, this message translates to:
  /// **'Edit monthly limit'**
  String get editMonthlyLimit;

  /// No description provided for @monthlyLimitHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a value between 10 and 10000'**
  String get monthlyLimitHint;

  /// No description provided for @invalidLimit.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid limit (10-10000)'**
  String get invalidLimit;

  /// No description provided for @connectionOk.
  ///
  /// In en, this message translates to:
  /// **'Connection OK'**
  String get connectionOk;

  /// No description provided for @fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get fingerprint;

  /// No description provided for @biometricConfirmedPin.
  ///
  /// In en, this message translates to:
  /// **'Biometric confirmed — enter PIN once to issue server token.'**
  String get biometricConfirmedPin;

  /// No description provided for @internetNeededForKeys.
  ///
  /// In en, this message translates to:
  /// **'Internet required to modify encrypted server keys.'**
  String get internetNeededForKeys;

  /// No description provided for @apiKeyLabel.
  ///
  /// In en, this message translates to:
  /// **'API Key'**
  String get apiKeyLabel;

  /// No description provided for @removeKeyConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove this API key from the encrypted vault?'**
  String get removeKeyConfirm;

  /// No description provided for @apiKeyRemoved.
  ///
  /// In en, this message translates to:
  /// **'API key removed.'**
  String get apiKeyRemoved;

  /// No description provided for @androidMapsNote.
  ///
  /// In en, this message translates to:
  /// **'The Android Maps SDK key is compiled into the APK manifest. Saving a replacement marks status as Pending Update until the next signed release.'**
  String get androidMapsNote;

  /// No description provided for @masterKeyMissing.
  ///
  /// In en, this message translates to:
  /// **'CREDENTIALS_MASTER_KEY is not configured on the bike-api Worker. Add it as a Cloudflare Worker secret before saving keys.'**
  String get masterKeyMissing;

  /// No description provided for @pinWelcomeBack.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get pinWelcomeBack;

  /// No description provided for @pinCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your 4-digit PIN'**
  String get pinCreateTitle;

  /// No description provided for @pinConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm your PIN'**
  String get pinConfirmTitle;

  /// No description provided for @pinSetupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Protects your rides, fuel logs, RC & PUC photos.'**
  String get pinSetupSubtitle;

  /// No description provided for @pinUnlockSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your PIN to unlock My Bike'**
  String get pinUnlockSubtitle;

  /// No description provided for @pinOfflineUnlockSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock offline with your enrolled PIN'**
  String get pinOfflineUnlockSubtitle;

  /// No description provided for @pinOfflineServerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Cannot reach server. Retry when online.'**
  String get pinOfflineServerSubtitle;

  /// No description provided for @pinConnectOnce.
  ///
  /// In en, this message translates to:
  /// **'Connect to internet once to set up this device.'**
  String get pinConnectOnce;

  /// No description provided for @pinIncorrect.
  ///
  /// In en, this message translates to:
  /// **'Incorrect PIN.'**
  String get pinIncorrect;

  /// No description provided for @pinOfflineIncorrect.
  ///
  /// In en, this message translates to:
  /// **'Offline — incorrect PIN.'**
  String get pinOfflineIncorrect;

  /// No description provided for @pinMismatch.
  ///
  /// In en, this message translates to:
  /// **'PINs did not match. Try again.'**
  String get pinMismatch;

  /// No description provided for @retryConnection.
  ///
  /// In en, this message translates to:
  /// **'Retry connection'**
  String get retryConnection;

  /// No description provided for @unlockMyBike.
  ///
  /// In en, this message translates to:
  /// **'Unlock My Bike'**
  String get unlockMyBike;

  /// No description provided for @originLabel.
  ///
  /// In en, this message translates to:
  /// **'Origin'**
  String get originLabel;

  /// No description provided for @destinationLabel.
  ///
  /// In en, this message translates to:
  /// **'Destination'**
  String get destinationLabel;

  /// No description provided for @useCurrentGps.
  ///
  /// In en, this message translates to:
  /// **'Use current GPS'**
  String get useCurrentGps;

  /// No description provided for @destNameOptional.
  ///
  /// In en, this message translates to:
  /// **'Destination name (optional)'**
  String get destNameOptional;

  /// No description provided for @swapPoints.
  ///
  /// In en, this message translates to:
  /// **'Swap origin & destination'**
  String get swapPoints;

  /// No description provided for @addViaPoint.
  ///
  /// In en, this message translates to:
  /// **'+ Via point'**
  String get addViaPoint;

  /// No description provided for @hideViaPoint.
  ///
  /// In en, this message translates to:
  /// **'Hide via'**
  String get hideViaPoint;

  /// No description provided for @viaPointNote.
  ///
  /// In en, this message translates to:
  /// **'Via / bypass point (compared separately)'**
  String get viaPointNote;

  /// No description provided for @compareRoutes.
  ///
  /// In en, this message translates to:
  /// **'Compare two-wheeler routes'**
  String get compareRoutes;

  /// No description provided for @comparingDots.
  ///
  /// In en, this message translates to:
  /// **'Comparing...'**
  String get comparingDots;

  /// No description provided for @saveDestination.
  ///
  /// In en, this message translates to:
  /// **'Save destination'**
  String get saveDestination;

  /// No description provided for @savedPlaces.
  ///
  /// In en, this message translates to:
  /// **'Saved places'**
  String get savedPlaces;

  /// No description provided for @turnOnLocation.
  ///
  /// In en, this message translates to:
  /// **'Turn on location services first.'**
  String get turnOnLocation;

  /// No description provided for @locPermDeniedEnter.
  ///
  /// In en, this message translates to:
  /// **'Location permission denied — enter coordinates or saved place.'**
  String get locPermDeniedEnter;

  /// No description provided for @invalidCoords.
  ///
  /// In en, this message translates to:
  /// **'Enter valid origin and destination coordinates.'**
  String get invalidCoords;

  /// No description provided for @enterPlaceCoords.
  ///
  /// In en, this message translates to:
  /// **'Enter a place name and valid destination coordinates.'**
  String get enterPlaceCoords;

  /// No description provided for @placeSaved.
  ///
  /// In en, this message translates to:
  /// **'Place saved!'**
  String get placeSaved;

  /// No description provided for @routingUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Routing unavailable.'**
  String get routingUnavailable;

  /// No description provided for @estPetrol.
  ///
  /// In en, this message translates to:
  /// **'Est. petrol'**
  String get estPetrol;

  /// No description provided for @estCost.
  ///
  /// In en, this message translates to:
  /// **'Est. cost'**
  String get estCost;

  /// No description provided for @yourHistory.
  ///
  /// In en, this message translates to:
  /// **'Your history'**
  String get yourHistory;

  /// No description provided for @tripsLabel.
  ///
  /// In en, this message translates to:
  /// **'trips'**
  String get tripsLabel;

  /// No description provided for @typicalLabel.
  ///
  /// In en, this message translates to:
  /// **'Typical'**
  String get typicalLabel;

  /// No description provided for @medianLabel.
  ///
  /// In en, this message translates to:
  /// **'Median'**
  String get medianLabel;

  /// No description provided for @moreHistoryNeeded.
  ///
  /// In en, this message translates to:
  /// **'More comparable trips needed (min 3).'**
  String get moreHistoryNeeded;

  /// No description provided for @deleteTraceTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete GPS trace?'**
  String get deleteTraceTitle;

  /// No description provided for @deleteTraceBody.
  ///
  /// In en, this message translates to:
  /// **'This removes the recorded route coordinates only. Distance totals, earnings, fuel, and expenses stay intact.'**
  String get deleteTraceBody;

  /// No description provided for @deleteTraceBtn.
  ///
  /// In en, this message translates to:
  /// **'Delete trace'**
  String get deleteTraceBtn;

  /// No description provided for @deleteTraceOnlyBtn.
  ///
  /// In en, this message translates to:
  /// **'Delete GPS trace only'**
  String get deleteTraceOnlyBtn;

  /// No description provided for @traceRemovedMsg.
  ///
  /// In en, this message translates to:
  /// **'GPS trace removed; financial history preserved.'**
  String get traceRemovedMsg;

  /// No description provided for @noGpsTrace.
  ///
  /// In en, this message translates to:
  /// **'No GPS trace stored for this ride.'**
  String get noGpsTrace;

  /// No description provided for @odoDistance.
  ///
  /// In en, this message translates to:
  /// **'Odometer distance'**
  String get odoDistance;

  /// No description provided for @gpsDistance.
  ///
  /// In en, this message translates to:
  /// **'GPS distance'**
  String get gpsDistance;

  /// No description provided for @plannedDistance.
  ///
  /// In en, this message translates to:
  /// **'Planned distance'**
  String get plannedDistance;

  /// No description provided for @unavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get unavailable;

  /// No description provided for @elapsedMoving.
  ///
  /// In en, this message translates to:
  /// **'Elapsed / Moving'**
  String get elapsedMoving;

  /// No description provided for @gpsGaps.
  ///
  /// In en, this message translates to:
  /// **'GPS gaps'**
  String get gpsGaps;

  /// No description provided for @estFuelUsed.
  ///
  /// In en, this message translates to:
  /// **'Est. fuel used'**
  String get estFuelUsed;

  /// No description provided for @stopsTimeline.
  ///
  /// In en, this message translates to:
  /// **'Stops timeline'**
  String get stopsTimeline;

  /// No description provided for @paidWorkJobs.
  ///
  /// In en, this message translates to:
  /// **'Paid work jobs'**
  String get paidWorkJobs;

  /// No description provided for @directExpenses.
  ///
  /// In en, this message translates to:
  /// **'Direct expenses'**
  String get directExpenses;

  /// No description provided for @correctionHistory.
  ///
  /// In en, this message translates to:
  /// **'Correction history'**
  String get correctionHistory;

  /// No description provided for @exportGpx.
  ///
  /// In en, this message translates to:
  /// **'Export GPX'**
  String get exportGpx;

  /// No description provided for @allClearAlerts.
  ///
  /// In en, this message translates to:
  /// **'All clear! No upcoming or overdue alerts.'**
  String get allClearAlerts;

  /// No description provided for @addBikeBtn.
  ///
  /// In en, this message translates to:
  /// **'Add new bike'**
  String get addBikeBtn;

  /// No description provided for @editBikeTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit bike'**
  String get editBikeTitle;

  /// No description provided for @bikeNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Bike name / nickname *'**
  String get bikeNameLabel;

  /// No description provided for @enterBikeName.
  ///
  /// In en, this message translates to:
  /// **'Enter a bike name'**
  String get enterBikeName;

  /// No description provided for @distanceModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Distance mode'**
  String get distanceModeLabel;

  /// No description provided for @modeGpsShort.
  ///
  /// In en, this message translates to:
  /// **'GPS only'**
  String get modeGpsShort;

  /// No description provided for @modeBothShort.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get modeBothShort;

  /// No description provided for @modeOdoShort.
  ///
  /// In en, this message translates to:
  /// **'Meter'**
  String get modeOdoShort;

  /// No description provided for @gpsOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'Meter off — no odometer reading required anywhere.'**
  String get gpsOnlyHint;

  /// No description provided for @plateOptional.
  ///
  /// In en, this message translates to:
  /// **'Plate No. (optional)'**
  String get plateOptional;

  /// No description provided for @tankSizeL.
  ///
  /// In en, this message translates to:
  /// **'Tank size (L)'**
  String get tankSizeL;

  /// No description provided for @mileageKmpl.
  ///
  /// In en, this message translates to:
  /// **'Mileage (km/L)'**
  String get mileageKmpl;

  /// No description provided for @petrolRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Petrol ₹/L'**
  String get petrolRateLabel;

  /// No description provided for @openingOdo.
  ///
  /// In en, this message translates to:
  /// **'Opening ODO (km)'**
  String get openingOdo;

  /// No description provided for @virtualOdoBase.
  ///
  /// In en, this message translates to:
  /// **'Virtual ODO baseline km (optional)'**
  String get virtualOdoBase;

  /// No description provided for @brandOptional.
  ///
  /// In en, this message translates to:
  /// **'Brand (optional)'**
  String get brandOptional;

  /// No description provided for @saveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get saveChanges;

  /// No description provided for @saveBike.
  ///
  /// In en, this message translates to:
  /// **'Save bike'**
  String get saveBike;

  /// No description provided for @bikeAdded.
  ///
  /// In en, this message translates to:
  /// **'Bike added!'**
  String get bikeAdded;

  /// No description provided for @bikeUpdated.
  ///
  /// In en, this message translates to:
  /// **'Bike updated'**
  String get bikeUpdated;

  /// No description provided for @scanDocExpiry.
  ///
  /// In en, this message translates to:
  /// **'Scan document (auto expiry)'**
  String get scanDocExpiry;

  /// No description provided for @saveDocument.
  ///
  /// In en, this message translates to:
  /// **'Save document'**
  String get saveDocument;

  /// No description provided for @saveReminder.
  ///
  /// In en, this message translates to:
  /// **'Save reminder'**
  String get saveReminder;

  /// No description provided for @viewAll.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get viewAll;

  /// No description provided for @manageServicesDocs.
  ///
  /// In en, this message translates to:
  /// **'Tap More to manage service & documents'**
  String get manageServicesDocs;

  /// No description provided for @tapUpdatesHint.
  ///
  /// In en, this message translates to:
  /// **'Ready to install inside My Bike.'**
  String get tapUpdatesHint;

  /// No description provided for @rideInterrupted.
  ///
  /// In en, this message translates to:
  /// **'Ride interrupted — resume or finish'**
  String get rideInterrupted;

  /// No description provided for @addPartMaint.
  ///
  /// In en, this message translates to:
  /// **'Add part / maintenance'**
  String get addPartMaint;

  /// No description provided for @maintenanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Maintenance'**
  String get maintenanceLabel;

  /// No description provided for @syncStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Sync status'**
  String get syncStatusLabel;

  /// No description provided for @syncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get syncNow;

  /// No description provided for @themeLabel.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get themeLabel;

  /// No description provided for @docsSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'RC, PUC & Insurance'**
  String get docsSectionTitle;

  /// No description provided for @docsMaskedHint.
  ///
  /// In en, this message translates to:
  /// **'Upload documents — numbers stay masked until tapped.'**
  String get docsMaskedHint;

  /// No description provided for @renewBtn.
  ///
  /// In en, this message translates to:
  /// **'Renew'**
  String get renewBtn;

  /// No description provided for @serviceScheduleTitle.
  ///
  /// In en, this message translates to:
  /// **'Service schedule'**
  String get serviceScheduleTitle;

  /// No description provided for @serviceHint.
  ///
  /// In en, this message translates to:
  /// **'Add your service due date or odometer km.'**
  String get serviceHint;

  /// No description provided for @autoBuiltLists.
  ///
  /// In en, this message translates to:
  /// **'Auto-built lists'**
  String get autoBuiltLists;

  /// No description provided for @voiceEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Voice entry'**
  String get voiceEntryTitle;

  /// No description provided for @voiceEntrySub.
  ///
  /// In en, this message translates to:
  /// **'Speak in English, Marathi or Hindi'**
  String get voiceEntrySub;

  /// No description provided for @exportBackupJson.
  ///
  /// In en, this message translates to:
  /// **'Export backup JSON'**
  String get exportBackupJson;

  /// No description provided for @privacyOmitNote.
  ///
  /// In en, this message translates to:
  /// **'Exact GPS coordinates, document numbers, and photos are omitted for privacy.'**
  String get privacyOmitNote;

  /// No description provided for @scanMeter.
  ///
  /// In en, this message translates to:
  /// **'Scan meter'**
  String get scanMeter;

  /// No description provided for @gallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get gallery;

  /// No description provided for @startGpsRide.
  ///
  /// In en, this message translates to:
  /// **'Start GPS Ride'**
  String get startGpsRide;

  /// No description provided for @confirmStartRide.
  ///
  /// In en, this message translates to:
  /// **'Confirm & start ride'**
  String get confirmStartRide;

  /// No description provided for @startingDots.
  ///
  /// In en, this message translates to:
  /// **'Starting...'**
  String get startingDots;

  /// No description provided for @purposeLabel.
  ///
  /// In en, this message translates to:
  /// **'Purpose'**
  String get purposeLabel;

  /// No description provided for @workShort.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get workShort;

  /// No description provided for @enterOpeningOdo.
  ///
  /// In en, this message translates to:
  /// **'Enter opening odometer reading'**
  String get enterOpeningOdo;

  /// No description provided for @closePrevTitle.
  ///
  /// In en, this message translates to:
  /// **'Close previous & start new?'**
  String get closePrevTitle;

  /// No description provided for @closePrevBtn.
  ///
  /// In en, this message translates to:
  /// **'Close previous & start new'**
  String get closePrevBtn;

  /// No description provided for @sameRideOvernight.
  ///
  /// In en, this message translates to:
  /// **'Same ride still active (overnight)'**
  String get sameRideOvernight;

  /// No description provided for @reviewEndRideTitle.
  ///
  /// In en, this message translates to:
  /// **'Review & end ride'**
  String get reviewEndRideTitle;

  /// No description provided for @saveEndRide.
  ///
  /// In en, this message translates to:
  /// **'Save & end ride'**
  String get saveEndRide;

  /// No description provided for @fullTankTitle.
  ///
  /// In en, this message translates to:
  /// **'Full tank'**
  String get fullTankTitle;

  /// No description provided for @fullTankSub.
  ///
  /// In en, this message translates to:
  /// **'Enables true full-to-full mileage'**
  String get fullTankSub;

  /// No description provided for @pumpNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Petrol pump name'**
  String get pumpNameLabel;

  /// No description provided for @saveFuel.
  ///
  /// In en, this message translates to:
  /// **'Save fuel'**
  String get saveFuel;

  /// No description provided for @fuelSaved.
  ///
  /// In en, this message translates to:
  /// **'Fuel entry saved!'**
  String get fuelSaved;

  /// No description provided for @addPaidJobTitle.
  ///
  /// In en, this message translates to:
  /// **'Add paid job (Rapido / work)'**
  String get addPaidJobTitle;

  /// No description provided for @netPayoutToggle.
  ///
  /// In en, this message translates to:
  /// **'Amount is already final net payout'**
  String get netPayoutToggle;

  /// No description provided for @grossFareLabel.
  ///
  /// In en, this message translates to:
  /// **'Gross fare (₹)'**
  String get grossFareLabel;

  /// No description provided for @netPayoutLabel.
  ///
  /// In en, this message translates to:
  /// **'Net payout (₹)'**
  String get netPayoutLabel;

  /// No description provided for @feeDedLabel.
  ///
  /// In en, this message translates to:
  /// **'Fee / ded. (₹)'**
  String get feeDedLabel;

  /// No description provided for @tipsExtraLabel.
  ///
  /// In en, this message translates to:
  /// **'Tips/extra (₹)'**
  String get tipsExtraLabel;

  /// No description provided for @parkingLabel.
  ///
  /// In en, this message translates to:
  /// **'Parking (₹)'**
  String get parkingLabel;

  /// No description provided for @tollLabel.
  ///
  /// In en, this message translates to:
  /// **'Toll (₹)'**
  String get tollLabel;

  /// No description provided for @pickupKm.
  ///
  /// In en, this message translates to:
  /// **'Pickup km'**
  String get pickupKm;

  /// No description provided for @paidKm.
  ///
  /// In en, this message translates to:
  /// **'Paid km'**
  String get paidKm;

  /// No description provided for @returnKm.
  ///
  /// In en, this message translates to:
  /// **'Return km'**
  String get returnKm;

  /// No description provided for @workDurationMin.
  ///
  /// In en, this message translates to:
  /// **'Work duration (min)'**
  String get workDurationMin;

  /// No description provided for @saveJob.
  ///
  /// In en, this message translates to:
  /// **'Save job'**
  String get saveJob;

  /// No description provided for @jobSaved.
  ///
  /// In en, this message translates to:
  /// **'Paid job saved!'**
  String get jobSaved;

  /// No description provided for @offerCalcTitle.
  ///
  /// In en, this message translates to:
  /// **'Offer calculator (preview only)'**
  String get offerCalcTitle;

  /// No description provided for @addRideExpenseTitle.
  ///
  /// In en, this message translates to:
  /// **'Add ride expense'**
  String get addRideExpenseTitle;

  /// No description provided for @categoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get categoryLabel;

  /// No description provided for @amountLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount (₹) *'**
  String get amountLabel;

  /// No description provided for @noteOptional.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get noteOptional;

  /// No description provided for @saveExpense.
  ///
  /// In en, this message translates to:
  /// **'Save expense'**
  String get saveExpense;

  /// No description provided for @expenseSaved.
  ///
  /// In en, this message translates to:
  /// **'Expense saved!'**
  String get expenseSaved;

  /// No description provided for @garageVendorLabel.
  ///
  /// In en, this message translates to:
  /// **'Garage / vendor name'**
  String get garageVendorLabel;

  /// No description provided for @partWorkItemLabel.
  ///
  /// In en, this message translates to:
  /// **'Part / work item *'**
  String get partWorkItemLabel;

  /// No description provided for @qtyLabel.
  ///
  /// In en, this message translates to:
  /// **'Qty'**
  String get qtyLabel;

  /// No description provided for @rateLabel.
  ///
  /// In en, this message translates to:
  /// **'Rate (₹)'**
  String get rateLabel;

  /// No description provided for @labourLabel.
  ///
  /// In en, this message translates to:
  /// **'Labour (₹)'**
  String get labourLabel;

  /// No description provided for @warrantyMonths.
  ///
  /// In en, this message translates to:
  /// **'Warranty (months)'**
  String get warrantyMonths;

  /// No description provided for @saveMaintenance.
  ///
  /// In en, this message translates to:
  /// **'Save maintenance'**
  String get saveMaintenance;

  /// No description provided for @maintSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved! Item & vendor lists updated.'**
  String get maintSaved;

  /// No description provided for @voiceSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Voice log (English / Marathi / Hindi)'**
  String get voiceSheetTitle;

  /// No description provided for @micDenied.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission denied'**
  String get micDenied;

  /// No description provided for @listeningTapStop.
  ///
  /// In en, this message translates to:
  /// **'Listening... tap to stop'**
  String get listeningTapStop;

  /// No description provided for @voiceHint.
  ///
  /// In en, this message translates to:
  /// **'Tap mic & speak (e.g. \"2.5 L petrol at 105.40\")'**
  String get voiceHint;

  /// No description provided for @voiceTypeHint.
  ///
  /// In en, this message translates to:
  /// **'Or type quick note here...'**
  String get voiceTypeHint;

  /// No description provided for @parsingDots.
  ///
  /// In en, this message translates to:
  /// **'Parsing...'**
  String get parsingDots;

  /// No description provided for @fillFormAuto.
  ///
  /// In en, this message translates to:
  /// **'Fill form automatically'**
  String get fillFormAuto;

  /// No description provided for @stopPlaceName.
  ///
  /// In en, this message translates to:
  /// **'Stop / Place name *'**
  String get stopPlaceName;

  /// No description provided for @enterPlaceName.
  ///
  /// In en, this message translates to:
  /// **'Enter a place name'**
  String get enterPlaceName;

  /// No description provided for @saveStop.
  ///
  /// In en, this message translates to:
  /// **'Save stop'**
  String get saveStop;

  /// No description provided for @stopAdded.
  ///
  /// In en, this message translates to:
  /// **'Stop added'**
  String get stopAdded;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
