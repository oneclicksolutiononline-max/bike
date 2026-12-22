import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_mr.dart';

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
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('mr')
  ];

  /// No description provided for @appTitle.
  ///
  /// In mr, this message translates to:
  /// **'माझी बाईक'**
  String get appTitle;

  /// No description provided for @chooseLanguageTitle.
  ///
  /// In mr, this message translates to:
  /// **'भाषा निवडा'**
  String get chooseLanguageTitle;

  /// No description provided for @chooseLanguageSubtitle.
  ///
  /// In mr, this message translates to:
  /// **'तुम्ही ही भाषा नंतर सेटिंग्ज > भाषा मधून कधीही बदलू शकता.'**
  String get chooseLanguageSubtitle;

  /// No description provided for @continueBtn.
  ///
  /// In mr, this message translates to:
  /// **'पुढे जा'**
  String get continueBtn;

  /// No description provided for @tabHome.
  ///
  /// In mr, this message translates to:
  /// **'आज'**
  String get tabHome;

  /// No description provided for @tabTrips.
  ///
  /// In mr, this message translates to:
  /// **'नोंदी'**
  String get tabTrips;

  /// No description provided for @tabCosts.
  ///
  /// In mr, this message translates to:
  /// **'खर्च'**
  String get tabCosts;

  /// No description provided for @tabReports.
  ///
  /// In mr, this message translates to:
  /// **'अहवाल'**
  String get tabReports;

  /// No description provided for @tabMore.
  ///
  /// In mr, this message translates to:
  /// **'अधिक'**
  String get tabMore;

  /// No description provided for @startRide.
  ///
  /// In mr, this message translates to:
  /// **'फेरी सुरू करा'**
  String get startRide;

  /// No description provided for @resumeRide.
  ///
  /// In mr, this message translates to:
  /// **'फेरी चालू ठेवा'**
  String get resumeRide;

  /// No description provided for @endRide.
  ///
  /// In mr, this message translates to:
  /// **'फेरी बंद करा'**
  String get endRide;

  /// No description provided for @pauseRide.
  ///
  /// In mr, this message translates to:
  /// **'थांबा'**
  String get pauseRide;

  /// No description provided for @resume.
  ///
  /// In mr, this message translates to:
  /// **'पुन्हा सुरू'**
  String get resume;

  /// No description provided for @planRoute.
  ///
  /// In mr, this message translates to:
  /// **'मार्ग पहा'**
  String get planRoute;

  /// No description provided for @addFuel.
  ///
  /// In mr, this message translates to:
  /// **'पेट्रोल भरा'**
  String get addFuel;

  /// No description provided for @addStop.
  ///
  /// In mr, this message translates to:
  /// **'थांबा जोडा'**
  String get addStop;

  /// No description provided for @addExpense.
  ///
  /// In mr, this message translates to:
  /// **'खर्च जोडा'**
  String get addExpense;

  /// No description provided for @addJob.
  ///
  /// In mr, this message translates to:
  /// **'भाडे नोंदवा'**
  String get addJob;

  /// No description provided for @offerCalc.
  ///
  /// In mr, this message translates to:
  /// **'ऑफर कॅल्क्युलेटर'**
  String get offerCalc;

  /// No description provided for @save.
  ///
  /// In mr, this message translates to:
  /// **'जतन करा'**
  String get save;

  /// No description provided for @cancel.
  ///
  /// In mr, this message translates to:
  /// **'रद्द करा'**
  String get cancel;

  /// No description provided for @retry.
  ///
  /// In mr, this message translates to:
  /// **'पुन्हा प्रयत्न'**
  String get retry;

  /// No description provided for @delete.
  ///
  /// In mr, this message translates to:
  /// **'हटवा'**
  String get delete;

  /// No description provided for @confirm.
  ///
  /// In mr, this message translates to:
  /// **'पुष्टी करा'**
  String get confirm;

  /// No description provided for @add.
  ///
  /// In mr, this message translates to:
  /// **'जोडा'**
  String get add;

  /// No description provided for @replace.
  ///
  /// In mr, this message translates to:
  /// **'बदला'**
  String get replace;

  /// No description provided for @remove.
  ///
  /// In mr, this message translates to:
  /// **'काढा'**
  String get remove;

  /// No description provided for @testConnection.
  ///
  /// In mr, this message translates to:
  /// **'कनेक्शन तपासा'**
  String get testConnection;

  /// No description provided for @enabled.
  ///
  /// In mr, this message translates to:
  /// **'सुरू'**
  String get enabled;

  /// No description provided for @disabled.
  ///
  /// In mr, this message translates to:
  /// **'बंद'**
  String get disabled;

  /// No description provided for @gpsOnly.
  ///
  /// In mr, this message translates to:
  /// **'मीटर बंद आहे (GPS)'**
  String get gpsOnly;

  /// No description provided for @odoOnly.
  ///
  /// In mr, this message translates to:
  /// **'फक्त ओडोमीटर'**
  String get odoOnly;

  /// No description provided for @bothMode.
  ///
  /// In mr, this message translates to:
  /// **'दोन्ही (GPS + मीटर)'**
  String get bothMode;

  /// No description provided for @meterUnavailable.
  ///
  /// In mr, this message translates to:
  /// **'मीटर बंद आहे'**
  String get meterUnavailable;

  /// No description provided for @purposePersonal.
  ///
  /// In mr, this message translates to:
  /// **'वैयक्तिक'**
  String get purposePersonal;

  /// No description provided for @purposeRapido.
  ///
  /// In mr, this message translates to:
  /// **'Rapido'**
  String get purposeRapido;

  /// No description provided for @purposeOtherWork.
  ///
  /// In mr, this message translates to:
  /// **'इतर काम'**
  String get purposeOtherWork;

  /// No description provided for @savedOnPhone.
  ///
  /// In mr, this message translates to:
  /// **'फोनवर जतन झाले'**
  String get savedOnPhone;

  /// No description provided for @syncPending.
  ///
  /// In mr, this message translates to:
  /// **'बॅकअप बाकी'**
  String get syncPending;

  /// No description provided for @synced.
  ///
  /// In mr, this message translates to:
  /// **'सिंक पूर्ण'**
  String get synced;

  /// No description provided for @needsAttention.
  ///
  /// In mr, this message translates to:
  /// **'लक्ष आवश्यक'**
  String get needsAttention;

  /// No description provided for @todayDistance.
  ///
  /// In mr, this message translates to:
  /// **'आजचे अंतर'**
  String get todayDistance;

  /// No description provided for @estFuelCost.
  ///
  /// In mr, this message translates to:
  /// **'अंदाजे इंधन खर्च'**
  String get estFuelCost;

  /// No description provided for @netEarnings.
  ///
  /// In mr, this message translates to:
  /// **'निव्वळ कमाई'**
  String get netEarnings;

  /// No description provided for @mileage.
  ///
  /// In mr, this message translates to:
  /// **'मायलेज'**
  String get mileage;

  /// No description provided for @setMileage.
  ///
  /// In mr, this message translates to:
  /// **'मायलेज सेट करा'**
  String get setMileage;

  /// No description provided for @setFuelPrice.
  ///
  /// In mr, this message translates to:
  /// **'पेट्रोल दर सेट करा'**
  String get setFuelPrice;

  /// No description provided for @gpsEstimate.
  ///
  /// In mr, this message translates to:
  /// **'GPS अंदाज'**
  String get gpsEstimate;

  /// No description provided for @comingUp.
  ///
  /// In mr, this message translates to:
  /// **'पुढील कामे'**
  String get comingUp;

  /// No description provided for @rideActive.
  ///
  /// In mr, this message translates to:
  /// **'फेरी सुरू आहे'**
  String get rideActive;

  /// No description provided for @ridePaused.
  ///
  /// In mr, this message translates to:
  /// **'फेरी थांबवली'**
  String get ridePaused;

  /// No description provided for @liveKm.
  ///
  /// In mr, this message translates to:
  /// **'अंतर'**
  String get liveKm;

  /// No description provided for @elapsedTime.
  ///
  /// In mr, this message translates to:
  /// **'एकूण वेळ'**
  String get elapsedTime;

  /// No description provided for @movingTime.
  ///
  /// In mr, this message translates to:
  /// **'चालण्याचा वेळ'**
  String get movingTime;

  /// No description provided for @speed.
  ///
  /// In mr, this message translates to:
  /// **'वेग'**
  String get speed;

  /// No description provided for @gpsGood.
  ///
  /// In mr, this message translates to:
  /// **'GPS चांगले'**
  String get gpsGood;

  /// No description provided for @gpsWeak.
  ///
  /// In mr, this message translates to:
  /// **'GPS कमजोर'**
  String get gpsWeak;

  /// No description provided for @gpsAcquiring.
  ///
  /// In mr, this message translates to:
  /// **'GPS शोधत आहे'**
  String get gpsAcquiring;

  /// No description provided for @gpsDenied.
  ///
  /// In mr, this message translates to:
  /// **'लोकेशन परवानगी नाही'**
  String get gpsDenied;

  /// No description provided for @gapWarning.
  ///
  /// In mr, this message translates to:
  /// **'GPS खंड आढळला'**
  String get gapWarning;

  /// No description provided for @offlineMode.
  ///
  /// In mr, this message translates to:
  /// **'ऑफलाइन मोड'**
  String get offlineMode;

  /// No description provided for @shortest.
  ///
  /// In mr, this message translates to:
  /// **'सर्वात जवळचा'**
  String get shortest;

  /// No description provided for @fastest.
  ///
  /// In mr, this message translates to:
  /// **'सर्वात वेगवान'**
  String get fastest;

  /// No description provided for @navigateInMaps.
  ///
  /// In mr, this message translates to:
  /// **'Google Maps मध्ये चालवा'**
  String get navigateInMaps;

  /// No description provided for @betaWarning.
  ///
  /// In mr, this message translates to:
  /// **'दुचाकी मार्ग बीटा मध्ये आहेत — रस्त्यावरील चिन्हांचे पालन करा.'**
  String get betaWarning;

  /// No description provided for @appUpdates.
  ///
  /// In mr, this message translates to:
  /// **'अ‍ॅप अपडेट्स'**
  String get appUpdates;

  /// No description provided for @checkNow.
  ///
  /// In mr, this message translates to:
  /// **'आता तपासा'**
  String get checkNow;

  /// No description provided for @updateNow.
  ///
  /// In mr, this message translates to:
  /// **'अपडेट करा'**
  String get updateNow;

  /// No description provided for @later.
  ///
  /// In mr, this message translates to:
  /// **'नंतर'**
  String get later;

  /// No description provided for @install.
  ///
  /// In mr, this message translates to:
  /// **'इन्स्टॉल करा'**
  String get install;

  /// No description provided for @wifiOnly.
  ///
  /// In mr, this message translates to:
  /// **'फक्त Wi-Fi वर डाउनलोड'**
  String get wifiOnly;

  /// No description provided for @upToDate.
  ///
  /// In mr, this message translates to:
  /// **'अ‍ॅप अद्ययावत आहे'**
  String get upToDate;

  /// No description provided for @settingsTitle.
  ///
  /// In mr, this message translates to:
  /// **'सेटिंग्ज'**
  String get settingsTitle;

  /// No description provided for @secMyProfile.
  ///
  /// In mr, this message translates to:
  /// **'माझी प्रोफाइल'**
  String get secMyProfile;

  /// No description provided for @secMyVehicles.
  ///
  /// In mr, this message translates to:
  /// **'माझी वाहने'**
  String get secMyVehicles;

  /// No description provided for @secLanguage.
  ///
  /// In mr, this message translates to:
  /// **'भाषा'**
  String get secLanguage;

  /// No description provided for @secAppearance.
  ///
  /// In mr, this message translates to:
  /// **'दिसावा (थीम)'**
  String get secAppearance;

  /// No description provided for @secGpsTracking.
  ///
  /// In mr, this message translates to:
  /// **'GPS आणि ट्रॅकिंग'**
  String get secGpsTracking;

  /// No description provided for @secMapsNav.
  ///
  /// In mr, this message translates to:
  /// **'नकाशे आणि मार्ग'**
  String get secMapsNav;

  /// No description provided for @secAiAssistant.
  ///
  /// In mr, this message translates to:
  /// **'AI सहाय्यक'**
  String get secAiAssistant;

  /// No description provided for @secApiIntegrations.
  ///
  /// In mr, this message translates to:
  /// **'API आणि जोडण्या'**
  String get secApiIntegrations;

  /// No description provided for @secNotifications.
  ///
  /// In mr, this message translates to:
  /// **'सूचना'**
  String get secNotifications;

  /// No description provided for @secBackupRestore.
  ///
  /// In mr, this message translates to:
  /// **'बॅकअप आणि पुनर्संचयित'**
  String get secBackupRestore;

  /// No description provided for @secPrivacySecurity.
  ///
  /// In mr, this message translates to:
  /// **'गोपनीयता आणि सुरक्षा'**
  String get secPrivacySecurity;

  /// No description provided for @secAppUpdates.
  ///
  /// In mr, this message translates to:
  /// **'अ‍ॅप अपडेट्स'**
  String get secAppUpdates;

  /// No description provided for @secAboutApp.
  ///
  /// In mr, this message translates to:
  /// **'अ‍ॅपबद्दल'**
  String get secAboutApp;

  /// No description provided for @apiVerifyPinTitle.
  ///
  /// In mr, this message translates to:
  /// **'सुरक्षा पडताळणी'**
  String get apiVerifyPinTitle;

  /// No description provided for @apiVerifyPinDesc.
  ///
  /// In mr, this message translates to:
  /// **'API की बदलण्यापूर्वी तुमचा PIN किंवा फिंगरप्रिंट पडताळा.'**
  String get apiVerifyPinDesc;

  /// No description provided for @apiPendingUpdate.
  ///
  /// In mr, this message translates to:
  /// **'नवीन APK अपडेट आवश्यक'**
  String get apiPendingUpdate;

  /// No description provided for @apiConnected.
  ///
  /// In mr, this message translates to:
  /// **'जोडलेले'**
  String get apiConnected;

  /// No description provided for @apiNotConfigured.
  ///
  /// In mr, this message translates to:
  /// **'सेट केलेले नाही'**
  String get apiNotConfigured;

  /// No description provided for @apiInvalid.
  ///
  /// In mr, this message translates to:
  /// **'अवैध की'**
  String get apiInvalid;

  /// No description provided for @apiError.
  ///
  /// In mr, this message translates to:
  /// **'त्रुटी'**
  String get apiError;

  /// No description provided for @apiLastTested.
  ///
  /// In mr, this message translates to:
  /// **'शेवटची तपासणी'**
  String get apiLastTested;

  /// No description provided for @apiLastUpdated.
  ///
  /// In mr, this message translates to:
  /// **'शेवटचा बदल'**
  String get apiLastUpdated;

  /// No description provided for @apiMonthlyUsage.
  ///
  /// In mr, this message translates to:
  /// **'मासिक वापर'**
  String get apiMonthlyUsage;

  /// No description provided for @aiAnalyzeExpenses.
  ///
  /// In mr, this message translates to:
  /// **'खर्च विश्लेषण'**
  String get aiAnalyzeExpenses;

  /// No description provided for @aiAnalyzeMileage.
  ///
  /// In mr, this message translates to:
  /// **'मायलेज विश्लेषण'**
  String get aiAnalyzeMileage;

  /// No description provided for @aiAnalyzeProfit.
  ///
  /// In mr, this message translates to:
  /// **'नफा विश्लेषण'**
  String get aiAnalyzeProfit;

  /// No description provided for @aiAnalyzeMaint.
  ///
  /// In mr, this message translates to:
  /// **'सर्व्हिस सल्ला'**
  String get aiAnalyzeMaint;

  /// No description provided for @aiConfirmBeforeSave.
  ///
  /// In mr, this message translates to:
  /// **'AI ने सुचवलेली माहिती जतन करण्यापूर्वी नेहमी तपासा.'**
  String get aiConfirmBeforeSave;

  /// No description provided for @aiMonthlyLimit.
  ///
  /// In mr, this message translates to:
  /// **'मासिक वापर मर्यादा'**
  String get aiMonthlyLimit;

  /// No description provided for @aiModel.
  ///
  /// In mr, this message translates to:
  /// **'AI मॉडेल'**
  String get aiModel;

  /// No description provided for @themeLight.
  ///
  /// In mr, this message translates to:
  /// **'लाइट'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In mr, this message translates to:
  /// **'डार्क'**
  String get themeDark;

  /// No description provided for @themeSystem.
  ///
  /// In mr, this message translates to:
  /// **'सिस्टमनुसार'**
  String get themeSystem;

  /// No description provided for @logout.
  ///
  /// In mr, this message translates to:
  /// **'लॉग आउट'**
  String get logout;

  /// No description provided for @endRideBeforeLogout.
  ///
  /// In mr, this message translates to:
  /// **'लॉग आउट करण्यापूर्वी फेरी बंद करा'**
  String get endRideBeforeLogout;

  /// No description provided for @exportReport.
  ///
  /// In mr, this message translates to:
  /// **'अहवाल डाउनलोड करा'**
  String get exportReport;

  /// No description provided for @exportExcel.
  ///
  /// In mr, this message translates to:
  /// **'Excel (.xlsx) डाउनलोड करा'**
  String get exportExcel;

  /// No description provided for @exportPdf.
  ///
  /// In mr, this message translates to:
  /// **'PDF (A4) प्रिंट / जतन करा'**
  String get exportPdf;

  /// No description provided for @allCaughtUp.
  ///
  /// In mr, this message translates to:
  /// **'सर्व कामे पूर्ण आहेत'**
  String get allCaughtUp;

  /// No description provided for @noTripsYet.
  ///
  /// In mr, this message translates to:
  /// **'या महिन्यात अजून फेऱ्या नाहीत.'**
  String get noTripsYet;

  /// No description provided for @addBikeTitle.
  ///
  /// In mr, this message translates to:
  /// **'तुमची बाईक जोडा'**
  String get addBikeTitle;

  /// No description provided for @addBikeSub.
  ///
  /// In mr, this message translates to:
  /// **'मीटर बंद असले तरी GPS ने अंतर मोजता येते.'**
  String get addBikeSub;

  /// No description provided for @ownerPinProtected.
  ///
  /// In mr, this message translates to:
  /// **'मालक · PIN सुरक्षित'**
  String get ownerPinProtected;

  /// No description provided for @pendingCountLabel.
  ///
  /// In mr, this message translates to:
  /// **'बाकी'**
  String get pendingCountLabel;

  /// No description provided for @savedMsg.
  ///
  /// In mr, this message translates to:
  /// **'जतन झाले'**
  String get savedMsg;

  /// No description provided for @savingDots.
  ///
  /// In mr, this message translates to:
  /// **'जतन होत आहे...'**
  String get savingDots;

  /// No description provided for @checkingDots.
  ///
  /// In mr, this message translates to:
  /// **'तपासत आहे...'**
  String get checkingDots;

  /// No description provided for @neverChecked.
  ///
  /// In mr, this message translates to:
  /// **'कधीही तपासलेले नाही'**
  String get neverChecked;

  /// No description provided for @lastCheckedLabel.
  ///
  /// In mr, this message translates to:
  /// **'शेवटची तपासणी'**
  String get lastCheckedLabel;

  /// No description provided for @newVersionLabel.
  ///
  /// In mr, this message translates to:
  /// **'नवीन'**
  String get newVersionLabel;

  /// No description provided for @buildLabel.
  ///
  /// In mr, this message translates to:
  /// **'बिल्ड'**
  String get buildLabel;

  /// No description provided for @editMonthlyLimit.
  ///
  /// In mr, this message translates to:
  /// **'मासिक मर्यादा बदला'**
  String get editMonthlyLimit;

  /// No description provided for @monthlyLimitHint.
  ///
  /// In mr, this message translates to:
  /// **'१० ते १०००० दरम्यान संख्या टाका'**
  String get monthlyLimitHint;

  /// No description provided for @invalidLimit.
  ///
  /// In mr, this message translates to:
  /// **'वैध मर्यादा टाका (१०-१००००)'**
  String get invalidLimit;

  /// No description provided for @connectionOk.
  ///
  /// In mr, this message translates to:
  /// **'कनेक्शन यशस्वी'**
  String get connectionOk;

  /// No description provided for @fingerprint.
  ///
  /// In mr, this message translates to:
  /// **'फिंगरप्रिंट'**
  String get fingerprint;

  /// No description provided for @biometricConfirmedPin.
  ///
  /// In mr, this message translates to:
  /// **'फिंगरप्रिंट पडताळणी झाली — सर्व्हर टोकनसाठी एकदा PIN टाका.'**
  String get biometricConfirmedPin;

  /// No description provided for @internetNeededForKeys.
  ///
  /// In mr, this message translates to:
  /// **'एन्क्रिप्टेड सर्व्हर की बदलण्यासाठी इंटरनेट आवश्यक आहे.'**
  String get internetNeededForKeys;

  /// No description provided for @apiKeyLabel.
  ///
  /// In mr, this message translates to:
  /// **'API की'**
  String get apiKeyLabel;

  /// No description provided for @removeKeyConfirm.
  ///
  /// In mr, this message translates to:
  /// **'ही API की एन्क्रिप्टेड व्हॉल्टमधून काढायची का?'**
  String get removeKeyConfirm;

  /// No description provided for @apiKeyRemoved.
  ///
  /// In mr, this message translates to:
  /// **'API की काढली.'**
  String get apiKeyRemoved;

  /// No description provided for @androidMapsNote.
  ///
  /// In mr, this message translates to:
  /// **'Android Maps SDK की APK मध्ये बिल्डच्या वेळी जोडली जाते. नवीन की जतन केल्यावर \"नवीन APK अपडेट आवश्यक\" दिसेल.'**
  String get androidMapsNote;

  /// No description provided for @masterKeyMissing.
  ///
  /// In mr, this message translates to:
  /// **'Worker वर CREDENTIALS_MASTER_KEY सेट केलेले नाही. सुरक्षित एन्क्रिप्शनसाठी ते Cloudflare Secret म्हणून जोडा.'**
  String get masterKeyMissing;

  /// No description provided for @pinWelcomeBack.
  ///
  /// In mr, this message translates to:
  /// **'पुन्हा स्वागत आहे'**
  String get pinWelcomeBack;

  /// No description provided for @pinCreateTitle.
  ///
  /// In mr, this message translates to:
  /// **'तुमचा ४-अंकी PIN तयार करा'**
  String get pinCreateTitle;

  /// No description provided for @pinConfirmTitle.
  ///
  /// In mr, this message translates to:
  /// **'PIN पुन्हा टाकून पुष्टी करा'**
  String get pinConfirmTitle;

  /// No description provided for @pinSetupSubtitle.
  ///
  /// In mr, this message translates to:
  /// **'तुमच्या फेऱ्या, पेट्रोल नोंदी, RC आणि PUC फोटो सुरक्षित राहतील.'**
  String get pinSetupSubtitle;

  /// No description provided for @pinUnlockSubtitle.
  ///
  /// In mr, this message translates to:
  /// **'माझी बाईक उघडण्यासाठी PIN टाका'**
  String get pinUnlockSubtitle;

  /// No description provided for @pinOfflineUnlockSubtitle.
  ///
  /// In mr, this message translates to:
  /// **'ऑफलाइन अनलॉक करण्यासाठी तुमचा PIN टाका'**
  String get pinOfflineUnlockSubtitle;

  /// No description provided for @pinOfflineServerSubtitle.
  ///
  /// In mr, this message translates to:
  /// **'सर्व्हरशी संपर्क होऊ शकला नाही. ऑनलाइन झाल्यावर पुन्हा प्रयत्न करा.'**
  String get pinOfflineServerSubtitle;

  /// No description provided for @pinConnectOnce.
  ///
  /// In mr, this message translates to:
  /// **'हे डिव्हाइस सेट करण्यासाठी एकदा इंटरनेटशी जोडा.'**
  String get pinConnectOnce;

  /// No description provided for @pinIncorrect.
  ///
  /// In mr, this message translates to:
  /// **'चुकीचा PIN.'**
  String get pinIncorrect;

  /// No description provided for @pinOfflineIncorrect.
  ///
  /// In mr, this message translates to:
  /// **'ऑफलाइन — चुकीचा PIN.'**
  String get pinOfflineIncorrect;

  /// No description provided for @pinMismatch.
  ///
  /// In mr, this message translates to:
  /// **'दोन्ही PIN जुळले नाहीत. पुन्हा प्रयत्न करा.'**
  String get pinMismatch;

  /// No description provided for @retryConnection.
  ///
  /// In mr, this message translates to:
  /// **'पुन्हा कनेक्शन तपासा'**
  String get retryConnection;

  /// No description provided for @unlockMyBike.
  ///
  /// In mr, this message translates to:
  /// **'माझी बाईक अनलॉक करा'**
  String get unlockMyBike;

  /// No description provided for @originLabel.
  ///
  /// In mr, this message translates to:
  /// **'सुरुवात (Origin)'**
  String get originLabel;

  /// No description provided for @destinationLabel.
  ///
  /// In mr, this message translates to:
  /// **'ठिकाण (Destination)'**
  String get destinationLabel;

  /// No description provided for @useCurrentGps.
  ///
  /// In mr, this message translates to:
  /// **'सध्याचे GPS वापरा'**
  String get useCurrentGps;

  /// No description provided for @destNameOptional.
  ///
  /// In mr, this message translates to:
  /// **'ठिकाणाचे नाव (ऐच्छिक)'**
  String get destNameOptional;

  /// No description provided for @swapPoints.
  ///
  /// In mr, this message translates to:
  /// **'सुरुवात व ठिकाण बदला'**
  String get swapPoints;

  /// No description provided for @addViaPoint.
  ///
  /// In mr, this message translates to:
  /// **'+ Via थांबा'**
  String get addViaPoint;

  /// No description provided for @hideViaPoint.
  ///
  /// In mr, this message translates to:
  /// **'Via लपवा'**
  String get hideViaPoint;

  /// No description provided for @viaPointNote.
  ///
  /// In mr, this message translates to:
  /// **'Via / बायपास बिंदू (स्वतंत्रपणे तुलना केली जाईल)'**
  String get viaPointNote;

  /// No description provided for @compareRoutes.
  ///
  /// In mr, this message translates to:
  /// **'दुचाकी मार्ग तपासा'**
  String get compareRoutes;

  /// No description provided for @comparingDots.
  ///
  /// In mr, this message translates to:
  /// **'तुलना सुरू आहे...'**
  String get comparingDots;

  /// No description provided for @saveDestination.
  ///
  /// In mr, this message translates to:
  /// **'ठिकाण जतन करा'**
  String get saveDestination;

  /// No description provided for @savedPlaces.
  ///
  /// In mr, this message translates to:
  /// **'जतन केलेली ठिकाणे'**
  String get savedPlaces;

  /// No description provided for @turnOnLocation.
  ///
  /// In mr, this message translates to:
  /// **'आधी लोकेशन सेवा सुरू करा.'**
  String get turnOnLocation;

  /// No description provided for @locPermDeniedEnter.
  ///
  /// In mr, this message translates to:
  /// **'लोकेशन परवानगी नाकारली — अक्षांश/रेखांश किंवा जतन ठिकाण निवडा.'**
  String get locPermDeniedEnter;

  /// No description provided for @invalidCoords.
  ///
  /// In mr, this message translates to:
  /// **'वैध सुरुवात आणि ठिकाणाचे निर्देशांक टाका.'**
  String get invalidCoords;

  /// No description provided for @enterPlaceCoords.
  ///
  /// In mr, this message translates to:
  /// **'ठिकाणाचे नाव आणि वैध निर्देशांक टाका.'**
  String get enterPlaceCoords;

  /// No description provided for @placeSaved.
  ///
  /// In mr, this message translates to:
  /// **'ठिकाण जतन झाले!'**
  String get placeSaved;

  /// No description provided for @routingUnavailable.
  ///
  /// In mr, this message translates to:
  /// **'मार्ग सेवा सध्या उपलब्ध नाही.'**
  String get routingUnavailable;

  /// No description provided for @estPetrol.
  ///
  /// In mr, this message translates to:
  /// **'अंदाजे पेट्रोल'**
  String get estPetrol;

  /// No description provided for @estCost.
  ///
  /// In mr, this message translates to:
  /// **'अंदाजे खर्च'**
  String get estCost;

  /// No description provided for @yourHistory.
  ///
  /// In mr, this message translates to:
  /// **'तुमचा इतिहास'**
  String get yourHistory;

  /// No description provided for @tripsLabel.
  ///
  /// In mr, this message translates to:
  /// **'फेऱ्या'**
  String get tripsLabel;

  /// No description provided for @typicalLabel.
  ///
  /// In mr, this message translates to:
  /// **'सामान्य'**
  String get typicalLabel;

  /// No description provided for @medianLabel.
  ///
  /// In mr, this message translates to:
  /// **'सरासरी वेळ'**
  String get medianLabel;

  /// No description provided for @moreHistoryNeeded.
  ///
  /// In mr, this message translates to:
  /// **'तुलनेसाठी किमान ३ समान फेऱ्या आवश्यक आहेत.'**
  String get moreHistoryNeeded;

  /// No description provided for @deleteTraceTitle.
  ///
  /// In mr, this message translates to:
  /// **'GPS ट्रॅक हटवायचा का?'**
  String get deleteTraceTitle;

  /// No description provided for @deleteTraceBody.
  ///
  /// In mr, this message translates to:
  /// **'फक्त नोंदवलेला मार्ग हटवला जाईल. अंतर, कमाई, इंधन आणि खर्च नोंदी सुरक्षित राहतील.'**
  String get deleteTraceBody;

  /// No description provided for @deleteTraceBtn.
  ///
  /// In mr, this message translates to:
  /// **'ट्रॅक हटवा'**
  String get deleteTraceBtn;

  /// No description provided for @deleteTraceOnlyBtn.
  ///
  /// In mr, this message translates to:
  /// **'फक्त GPS ट्रॅक हटवा'**
  String get deleteTraceOnlyBtn;

  /// No description provided for @traceRemovedMsg.
  ///
  /// In mr, this message translates to:
  /// **'GPS ट्रॅक हटवला; आर्थिक नोंदी सुरक्षित आहेत.'**
  String get traceRemovedMsg;

  /// No description provided for @noGpsTrace.
  ///
  /// In mr, this message translates to:
  /// **'या फेरीसाठी GPS ट्रॅक जतन नाही.'**
  String get noGpsTrace;

  /// No description provided for @odoDistance.
  ///
  /// In mr, this message translates to:
  /// **'ओडोमीटर अंतर'**
  String get odoDistance;

  /// No description provided for @gpsDistance.
  ///
  /// In mr, this message translates to:
  /// **'GPS अंतर'**
  String get gpsDistance;

  /// No description provided for @plannedDistance.
  ///
  /// In mr, this message translates to:
  /// **'नियोजित अंतर'**
  String get plannedDistance;

  /// No description provided for @unavailable.
  ///
  /// In mr, this message translates to:
  /// **'उपलब्ध नाही'**
  String get unavailable;

  /// No description provided for @elapsedMoving.
  ///
  /// In mr, this message translates to:
  /// **'एकूण / चाललेला वेळ'**
  String get elapsedMoving;

  /// No description provided for @gpsGaps.
  ///
  /// In mr, this message translates to:
  /// **'GPS खंड'**
  String get gpsGaps;

  /// No description provided for @estFuelUsed.
  ///
  /// In mr, this message translates to:
  /// **'अंदाजे वापरलेले इंधन'**
  String get estFuelUsed;

  /// No description provided for @stopsTimeline.
  ///
  /// In mr, this message translates to:
  /// **'थांब्यांची यादी'**
  String get stopsTimeline;

  /// No description provided for @paidWorkJobs.
  ///
  /// In mr, this message translates to:
  /// **'भाड्याच्या नोंदी'**
  String get paidWorkJobs;

  /// No description provided for @directExpenses.
  ///
  /// In mr, this message translates to:
  /// **'थेट खर्च'**
  String get directExpenses;

  /// No description provided for @correctionHistory.
  ///
  /// In mr, this message translates to:
  /// **'दुरुस्ती इतिहास'**
  String get correctionHistory;

  /// No description provided for @exportGpx.
  ///
  /// In mr, this message translates to:
  /// **'GPX डाउनलोड करा'**
  String get exportGpx;

  /// No description provided for @allClearAlerts.
  ///
  /// In mr, this message translates to:
  /// **'कोणतीही थकीत किंवा आगामी सूचना नाही.'**
  String get allClearAlerts;

  /// No description provided for @addBikeBtn.
  ///
  /// In mr, this message translates to:
  /// **'नवीन बाईक जोडा'**
  String get addBikeBtn;

  /// No description provided for @editBikeTitle.
  ///
  /// In mr, this message translates to:
  /// **'बाईक माहिती बदला'**
  String get editBikeTitle;

  /// No description provided for @bikeNameLabel.
  ///
  /// In mr, this message translates to:
  /// **'बाईकचे नाव *'**
  String get bikeNameLabel;

  /// No description provided for @enterBikeName.
  ///
  /// In mr, this message translates to:
  /// **'कृपया बाईकचे नाव टाका'**
  String get enterBikeName;

  /// No description provided for @distanceModeLabel.
  ///
  /// In mr, this message translates to:
  /// **'अंतर मोजण्याचा मोड'**
  String get distanceModeLabel;

  /// No description provided for @modeGpsShort.
  ///
  /// In mr, this message translates to:
  /// **'मीटर बंद'**
  String get modeGpsShort;

  /// No description provided for @modeBothShort.
  ///
  /// In mr, this message translates to:
  /// **'दोन्ही'**
  String get modeBothShort;

  /// No description provided for @modeOdoShort.
  ///
  /// In mr, this message translates to:
  /// **'मीटर'**
  String get modeOdoShort;

  /// No description provided for @gpsOnlyHint.
  ///
  /// In mr, this message translates to:
  /// **'मीटर बंद आहे — कुठेही ओडोमीटर रीडिंग आवश्यक नाही.'**
  String get gpsOnlyHint;

  /// No description provided for @plateOptional.
  ///
  /// In mr, this message translates to:
  /// **'नंबर प्लेट (ऐच्छिक)'**
  String get plateOptional;

  /// No description provided for @tankSizeL.
  ///
  /// In mr, this message translates to:
  /// **'टँक क्षमता (L)'**
  String get tankSizeL;

  /// No description provided for @mileageKmpl.
  ///
  /// In mr, this message translates to:
  /// **'मायलेज (km/L)'**
  String get mileageKmpl;

  /// No description provided for @petrolRateLabel.
  ///
  /// In mr, this message translates to:
  /// **'पेट्रोल ₹/L'**
  String get petrolRateLabel;

  /// No description provided for @openingOdo.
  ///
  /// In mr, this message translates to:
  /// **'सुरुवातीचे ओडोमीटर (km)'**
  String get openingOdo;

  /// No description provided for @virtualOdoBase.
  ///
  /// In mr, this message translates to:
  /// **'व्हर्च्युअल ओडो बेस (km, ऐच्छिक)'**
  String get virtualOdoBase;

  /// No description provided for @brandOptional.
  ///
  /// In mr, this message translates to:
  /// **'कंपनी (ऐच्छिक)'**
  String get brandOptional;

  /// No description provided for @saveChanges.
  ///
  /// In mr, this message translates to:
  /// **'बदल जतन करा'**
  String get saveChanges;

  /// No description provided for @saveBike.
  ///
  /// In mr, this message translates to:
  /// **'बाईक जतन करा'**
  String get saveBike;

  /// No description provided for @bikeAdded.
  ///
  /// In mr, this message translates to:
  /// **'बाईक जोडली!'**
  String get bikeAdded;

  /// No description provided for @bikeUpdated.
  ///
  /// In mr, this message translates to:
  /// **'बाईक अद्ययावत झाली'**
  String get bikeUpdated;

  /// No description provided for @scanDocExpiry.
  ///
  /// In mr, this message translates to:
  /// **'कागदपत्र स्कॅन करा (मुदत ऑटो)'**
  String get scanDocExpiry;

  /// No description provided for @saveDocument.
  ///
  /// In mr, this message translates to:
  /// **'कागदपत्र जतन करा'**
  String get saveDocument;

  /// No description provided for @saveReminder.
  ///
  /// In mr, this message translates to:
  /// **'स्मरणपत्र जतन करा'**
  String get saveReminder;

  /// No description provided for @viewAll.
  ///
  /// In mr, this message translates to:
  /// **'सर्व पहा'**
  String get viewAll;

  /// No description provided for @manageServicesDocs.
  ///
  /// In mr, this message translates to:
  /// **'सर्व्हिस आणि कागदपत्रे पाहण्यासाठी \'अधिक\' उघडा'**
  String get manageServicesDocs;

  /// No description provided for @tapUpdatesHint.
  ///
  /// In mr, this message translates to:
  /// **'इन्स्टॉल करण्यासाठी अधिक → अ‍ॅप अपडेट्स उघडा.'**
  String get tapUpdatesHint;

  /// No description provided for @rideInterrupted.
  ///
  /// In mr, this message translates to:
  /// **'फेरी अपूर्ण राहिली — सुरू किंवा बंद करा'**
  String get rideInterrupted;

  /// No description provided for @addPartMaint.
  ///
  /// In mr, this message translates to:
  /// **'पार्ट / मेंटेनन्स जोडा'**
  String get addPartMaint;

  /// No description provided for @maintenanceLabel.
  ///
  /// In mr, this message translates to:
  /// **'मेंटेनन्स'**
  String get maintenanceLabel;

  /// No description provided for @syncStatusLabel.
  ///
  /// In mr, this message translates to:
  /// **'सिंक स्थिती'**
  String get syncStatusLabel;

  /// No description provided for @syncNow.
  ///
  /// In mr, this message translates to:
  /// **'आता सिंक करा'**
  String get syncNow;

  /// No description provided for @languageLabel.
  ///
  /// In mr, this message translates to:
  /// **'भाषा / Language'**
  String get languageLabel;

  /// No description provided for @themeLabel.
  ///
  /// In mr, this message translates to:
  /// **'थीम'**
  String get themeLabel;

  /// No description provided for @docsSectionTitle.
  ///
  /// In mr, this message translates to:
  /// **'RC, PUC आणि इन्शुरन्स'**
  String get docsSectionTitle;

  /// No description provided for @docsMaskedHint.
  ///
  /// In mr, this message translates to:
  /// **'कागदपत्रे अपलोड करा — नंबर टॅप केल्याशिवाय लपलेले राहतात.'**
  String get docsMaskedHint;

  /// No description provided for @renewBtn.
  ///
  /// In mr, this message translates to:
  /// **'नूतनीकरण'**
  String get renewBtn;

  /// No description provided for @serviceScheduleTitle.
  ///
  /// In mr, this message translates to:
  /// **'सर्व्हिस वेळापत्रक'**
  String get serviceScheduleTitle;

  /// No description provided for @serviceHint.
  ///
  /// In mr, this message translates to:
  /// **'तुमची पुढील सर्व्हिस तारीख किंवा ओडोमीटर km जोडा.'**
  String get serviceHint;

  /// No description provided for @autoBuiltLists.
  ///
  /// In mr, this message translates to:
  /// **'ऑटो तयार याद्या'**
  String get autoBuiltLists;

  /// No description provided for @voiceEntryTitle.
  ///
  /// In mr, this message translates to:
  /// **'आवाजाने नोंद'**
  String get voiceEntryTitle;

  /// No description provided for @voiceEntrySub.
  ///
  /// In mr, this message translates to:
  /// **'मराठी, इंग्रजी किंवा हिंदीत बोला'**
  String get voiceEntrySub;

  /// No description provided for @exportBackupJson.
  ///
  /// In mr, this message translates to:
  /// **'बॅकअप JSON डाउनलोड करा'**
  String get exportBackupJson;

  /// No description provided for @privacyOmitNote.
  ///
  /// In mr, this message translates to:
  /// **'गोपनीयतेसाठी अचूक GPS निर्देशांक, कागदपत्र क्रमांक व फोटो अहवालात जोडले जात नाहीत.'**
  String get privacyOmitNote;

  /// No description provided for @scanMeter.
  ///
  /// In mr, this message translates to:
  /// **'मीटर स्कॅन'**
  String get scanMeter;

  /// No description provided for @gallery.
  ///
  /// In mr, this message translates to:
  /// **'गॅलरी'**
  String get gallery;

  /// No description provided for @startGpsRide.
  ///
  /// In mr, this message translates to:
  /// **'GPS फेरी सुरू करा'**
  String get startGpsRide;

  /// No description provided for @confirmStartRide.
  ///
  /// In mr, this message translates to:
  /// **'खात्री करून फेरी सुरू करा'**
  String get confirmStartRide;

  /// No description provided for @startingDots.
  ///
  /// In mr, this message translates to:
  /// **'सुरू होत आहे...'**
  String get startingDots;

  /// No description provided for @purposeLabel.
  ///
  /// In mr, this message translates to:
  /// **'प्रवासाचा उद्देश'**
  String get purposeLabel;

  /// No description provided for @workShort.
  ///
  /// In mr, this message translates to:
  /// **'काम'**
  String get workShort;

  /// No description provided for @enterOpeningOdo.
  ///
  /// In mr, this message translates to:
  /// **'सुरुवातीचे ओडोमीटर रीडिंग टाका'**
  String get enterOpeningOdo;

  /// No description provided for @closePrevTitle.
  ///
  /// In mr, this message translates to:
  /// **'मागील फेरी बंद करून नवीन सुरू करायची का?'**
  String get closePrevTitle;

  /// No description provided for @closePrevBtn.
  ///
  /// In mr, this message translates to:
  /// **'मागील बंद करून नवीन सुरू करा'**
  String get closePrevBtn;

  /// No description provided for @sameRideOvernight.
  ///
  /// In mr, this message translates to:
  /// **'तीच फेरी सुरू आहे (रात्रीची)'**
  String get sameRideOvernight;

  /// No description provided for @reviewEndRideTitle.
  ///
  /// In mr, this message translates to:
  /// **'तपासून फेरी बंद करा'**
  String get reviewEndRideTitle;

  /// No description provided for @saveEndRide.
  ///
  /// In mr, this message translates to:
  /// **'जतन करून फेरी बंद करा'**
  String get saveEndRide;

  /// No description provided for @fullTankTitle.
  ///
  /// In mr, this message translates to:
  /// **'फुल टँक'**
  String get fullTankTitle;

  /// No description provided for @fullTankSub.
  ///
  /// In mr, this message translates to:
  /// **'खरे फुल-टू-फुल मायलेज मोजण्यासाठी'**
  String get fullTankSub;

  /// No description provided for @pumpNameLabel.
  ///
  /// In mr, this message translates to:
  /// **'पेट्रोल पंपाचे नाव'**
  String get pumpNameLabel;

  /// No description provided for @saveFuel.
  ///
  /// In mr, this message translates to:
  /// **'पेट्रोल नोंद जतन करा'**
  String get saveFuel;

  /// No description provided for @fuelSaved.
  ///
  /// In mr, this message translates to:
  /// **'पेट्रोल नोंद जतन झाली!'**
  String get fuelSaved;

  /// No description provided for @addPaidJobTitle.
  ///
  /// In mr, this message translates to:
  /// **'भाडे नोंदवा (Rapido / काम)'**
  String get addPaidJobTitle;

  /// No description provided for @netPayoutToggle.
  ///
  /// In mr, this message translates to:
  /// **'रक्कम थेट निव्वळ पेआउट आहे'**
  String get netPayoutToggle;

  /// No description provided for @grossFareLabel.
  ///
  /// In mr, this message translates to:
  /// **'एकूण भाडे (₹)'**
  String get grossFareLabel;

  /// No description provided for @netPayoutLabel.
  ///
  /// In mr, this message translates to:
  /// **'निव्वळ पेआउट (₹)'**
  String get netPayoutLabel;

  /// No description provided for @feeDedLabel.
  ///
  /// In mr, this message translates to:
  /// **'कपात / फी (₹)'**
  String get feeDedLabel;

  /// No description provided for @tipsExtraLabel.
  ///
  /// In mr, this message translates to:
  /// **'टीप/अतिरिक्त (₹)'**
  String get tipsExtraLabel;

  /// No description provided for @parkingLabel.
  ///
  /// In mr, this message translates to:
  /// **'पार्किंग (₹)'**
  String get parkingLabel;

  /// No description provided for @tollLabel.
  ///
  /// In mr, this message translates to:
  /// **'टोल (₹)'**
  String get tollLabel;

  /// No description provided for @pickupKm.
  ///
  /// In mr, this message translates to:
  /// **'पिकअप km'**
  String get pickupKm;

  /// No description provided for @paidKm.
  ///
  /// In mr, this message translates to:
  /// **'भाड्याचे km'**
  String get paidKm;

  /// No description provided for @returnKm.
  ///
  /// In mr, this message translates to:
  /// **'परतीचे km'**
  String get returnKm;

  /// No description provided for @workDurationMin.
  ///
  /// In mr, this message translates to:
  /// **'कामाचा वेळ (मिनिटे)'**
  String get workDurationMin;

  /// No description provided for @saveJob.
  ///
  /// In mr, this message translates to:
  /// **'भाडे जतन करा'**
  String get saveJob;

  /// No description provided for @jobSaved.
  ///
  /// In mr, this message translates to:
  /// **'भाड्याची नोंद जतन झाली!'**
  String get jobSaved;

  /// No description provided for @offerCalcTitle.
  ///
  /// In mr, this message translates to:
  /// **'ऑफर कॅल्क्युलेटर (फक्त अंदाज)'**
  String get offerCalcTitle;

  /// No description provided for @addRideExpenseTitle.
  ///
  /// In mr, this message translates to:
  /// **'फेरी खर्च जोडा'**
  String get addRideExpenseTitle;

  /// No description provided for @categoryLabel.
  ///
  /// In mr, this message translates to:
  /// **'प्रकार'**
  String get categoryLabel;

  /// No description provided for @amountLabel.
  ///
  /// In mr, this message translates to:
  /// **'रक्कम (₹) *'**
  String get amountLabel;

  /// No description provided for @noteOptional.
  ///
  /// In mr, this message translates to:
  /// **'नोंद (ऐच्छिक)'**
  String get noteOptional;

  /// No description provided for @saveExpense.
  ///
  /// In mr, this message translates to:
  /// **'खर्च जतन करा'**
  String get saveExpense;

  /// No description provided for @expenseSaved.
  ///
  /// In mr, this message translates to:
  /// **'खर्च जतन झाला!'**
  String get expenseSaved;

  /// No description provided for @garageVendorLabel.
  ///
  /// In mr, this message translates to:
  /// **'गॅरेज / दुकान नाव'**
  String get garageVendorLabel;

  /// No description provided for @partWorkItemLabel.
  ///
  /// In mr, this message translates to:
  /// **'पार्ट / कामाचे नाव *'**
  String get partWorkItemLabel;

  /// No description provided for @qtyLabel.
  ///
  /// In mr, this message translates to:
  /// **'संख्या'**
  String get qtyLabel;

  /// No description provided for @rateLabel.
  ///
  /// In mr, this message translates to:
  /// **'दर (₹)'**
  String get rateLabel;

  /// No description provided for @labourLabel.
  ///
  /// In mr, this message translates to:
  /// **'मजुरी (₹)'**
  String get labourLabel;

  /// No description provided for @warrantyMonths.
  ///
  /// In mr, this message translates to:
  /// **'वॉरंटी (महिने)'**
  String get warrantyMonths;

  /// No description provided for @saveMaintenance.
  ///
  /// In mr, this message translates to:
  /// **'मेंटेनन्स जतन करा'**
  String get saveMaintenance;

  /// No description provided for @maintSaved.
  ///
  /// In mr, this message translates to:
  /// **'जतन झाले! पार्ट व दुकान यादी अद्ययावत.'**
  String get maintSaved;

  /// No description provided for @voiceSheetTitle.
  ///
  /// In mr, this message translates to:
  /// **'आवाजाने नोंद (मराठी / इंग्रजी / हिंदी)'**
  String get voiceSheetTitle;

  /// No description provided for @micDenied.
  ///
  /// In mr, this message translates to:
  /// **'मायक्रोफोन परवानगी नाकारली'**
  String get micDenied;

  /// No description provided for @listeningTapStop.
  ///
  /// In mr, this message translates to:
  /// **'ऐकत आहे... थांबवण्यासाठी टॅप करा'**
  String get listeningTapStop;

  /// No description provided for @voiceHint.
  ///
  /// In mr, this message translates to:
  /// **'माईकवर टॅप करून बोला (उदा. \"२.५ लिटर पेट्रोल १०५.४० दराने\")'**
  String get voiceHint;

  /// No description provided for @voiceTypeHint.
  ///
  /// In mr, this message translates to:
  /// **'किंवा येथे मजकूर टाईप करा...'**
  String get voiceTypeHint;

  /// No description provided for @parsingDots.
  ///
  /// In mr, this message translates to:
  /// **'समजून घेत आहे...'**
  String get parsingDots;

  /// No description provided for @fillFormAuto.
  ///
  /// In mr, this message translates to:
  /// **'फॉर्म आपोआप भरा'**
  String get fillFormAuto;

  /// No description provided for @stopPlaceName.
  ///
  /// In mr, this message translates to:
  /// **'थांबा / ठिकाणाचे नाव *'**
  String get stopPlaceName;

  /// No description provided for @enterPlaceName.
  ///
  /// In mr, this message translates to:
  /// **'ठिकाणाचे नाव टाका'**
  String get enterPlaceName;

  /// No description provided for @saveStop.
  ///
  /// In mr, this message translates to:
  /// **'थांबा जतन करा'**
  String get saveStop;

  /// No description provided for @stopAdded.
  ///
  /// In mr, this message translates to:
  /// **'थांबा जोडला'**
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
      <String>['en', 'mr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'mr':
      return AppLocalizationsMr();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
