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
