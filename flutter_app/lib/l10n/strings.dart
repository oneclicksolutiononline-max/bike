/// Natural English & Marathi localization + Devanagari numeral normalization.
class AppStrings {
  final String lang; // 'en' or 'mr'
  const AppStrings(this.lang);

  bool get isMr => lang == 'mr';

  static String normalizeDigits(String input) {
    final buf = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0x0966 && rune <= 0x096F) {
        buf.writeCharCode(0x30 + (rune - 0x0966));
      } else if (rune >= 0x0660 && rune <= 0x0669) {
        buf.writeCharCode(0x30 + (rune - 0x0660));
      } else {
        buf.writeCharCode(rune);
      }
    }
    return buf.toString();
  }

  static double? parseNum(String raw) {
    final cleaned = normalizeDigits(raw).replaceAll(',', '').trim();
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  // Navigation tabs
  String get tabHome => isMr ? 'आज' : 'Home';
  String get tabTrips => isMr ? 'नोंदी' : 'Trips';
  String get tabCosts => isMr ? 'खर्च' : 'Costs';
  String get tabReports => isMr ? 'अहवाल' : 'Reports';
  String get tabMore => isMr ? 'अधिक' : 'More';

  // Common actions
  String get startRide => isMr ? 'फेरी सुरू करा' : 'Start ride';
  String get resumeRide => isMr ? 'फेरी चालू ठेवा' : 'Resume / View ride';
  String get endRide => isMr ? 'फेरी बंद करा' : 'End ride';
  String get pauseRide => isMr ? 'थांबा' : 'Pause';
  String get resume => isMr ? 'पुन्हा सुरू' : 'Resume';
  String get planRoute => isMr ? 'मार्ग पहा' : 'Plan route';
  String get addFuel => isMr ? 'पेट्रोल भरा' : 'Add fuel';
  String get addStop => isMr ? 'थांबा जोडा' : 'Add stop';
  String get addExpense => isMr ? 'खर्च जोडा' : 'Expense';
  String get addJob => isMr ? 'भाडे नोंदवा' : 'Add job';
  String get offerCalc => isMr ? 'ऑफर कॅल्क्युलेटर' : 'Offer calculator';
  String get save => isMr ? 'जतन करा' : 'Save';
  String get cancel => isMr ? 'रद्द करा' : 'Cancel';
  String get retry => isMr ? 'पुन्हा प्रयत्न' : 'Retry';
  String get delete => isMr ? 'हटवा' : 'Delete';
  String get confirm => isMr ? 'पुष्टी करा' : 'Confirm';

  // Distance modes
  String get gpsOnly => isMr ? 'मीटर बंद आहे (GPS)' : 'GPS only (Meter off)';
  String get odoOnly => isMr ? 'फक्त ओडोमीटर' : 'Odometer only';
  String get bothMode => isMr ? 'दोन्ही (GPS + मीटर)' : 'Both (GPS + Meter)';
  String get meterUnavailable => isMr ? 'मीटर बंद आहे' : 'Meter unavailable';
  String get meterOffBadge => isMr ? 'मीटर बंद आहे' : 'Meter off';

  // Ride purposes
  String get purposePersonal => isMr ? 'वैयक्तिक' : 'Personal';
  String get purposeRapido => isMr ? 'Rapido' : 'Rapido';
  String get purposeOtherWork => isMr ? 'इतर काम' : 'Other work';

  // Sync states (truthful!)
  String get savedOnPhone => isMr ? 'फोनवर जतन झाले' : 'Saved on phone';
  String get syncPending => isMr ? 'बॅकअप बाकी' : 'Sync pending';
  String get synced => isMr ? 'सिंक पूर्ण' : 'Synced';
  String get needsAttention => isMr ? 'लक्ष आवश्यक' : 'Needs attention';

  // Home cards
  String get todayDistance => isMr ? 'आजचे अंतर' : "Today's distance";
  String get estFuelCost => isMr ? 'अंदाजे इंधन खर्च' : 'Est. fuel cost';
  String get netEarnings => isMr ? 'निव्वळ कमाई' : 'Net earnings';
  String get mileage => isMr ? 'मायलेज' : 'Mileage';
  String get setMileage => isMr ? 'मायलेज सेट करा' : 'Set mileage';
  String get setFuelPrice => isMr ? 'पेट्रोल दर सेट करा' : 'Set fuel price';
  String get gpsEstimate => isMr ? 'GPS अंदाज' : 'GPS estimate';
  String get comingUp => isMr ? 'पुढील कामे' : 'Coming up';

  // Active ride cockpit
  String get rideActive => isMr ? 'फेरी सुरू आहे' : 'Ride active';
  String get ridePaused => isMr ? 'फेरी थांबवली' : 'Ride paused';
  String get liveKm => isMr ? 'अंतर' : 'Distance';
  String get elapsedTime => isMr ? 'एकूण वेळ' : 'Elapsed';
  String get movingTime => isMr ? 'चालण्याचा वेळ' : 'Moving';
  String get speed => isMr ? 'वेग' : 'Speed';
  String get gpsGood => isMr ? 'GPS चांगले' : 'GPS good';
  String get gpsWeak => isMr ? 'GPS कमजोर' : 'Weak GPS';
  String get gpsAcquiring => isMr ? 'GPS शोधत आहे' : 'Acquiring GPS';
  String get gpsDenied => isMr ? 'लोकेशन परवानगी नाही' : 'Location denied';
  String get gapWarning => isMr ? 'GPS खंड आढळला' : 'GPS gap detected';
  String get offlineMode => isMr ? 'ऑफलाइन मोड' : 'Offline';

  // Route planner
  String get shortest => isMr ? 'सर्वात जवळचा' : 'Shortest';
  String get fastest => isMr ? 'सर्वात वेगवान' : 'Fastest';
  String get navigateInMaps =>
      isMr ? 'Google Maps मध्ये चालवा' : 'Navigate in Google Maps';
  String get betaWarning => isMr
      ? 'दुचाकी मार्ग बीटा मध्ये आहेत — रस्त्यावरील चिन्हांचे पालन करा.'
      : 'Two-wheeler routing is in beta — obey road signs and local rules.';

  // Updater
  String get appUpdates => isMr ? 'अ‍ॅप अपडेट्स' : 'App updates';
  String get checkNow => isMr ? 'आता तपासा' : 'Check now';
  String get updateNow => isMr ? 'अपडेट करा' : 'Update';
  String get later => isMr ? 'नंतर' : 'Later';
  String get install => isMr ? 'इन्स्टॉल करा' : 'Install';
  String get wifiOnly =>
      isMr ? 'फक्त Wi-Fi वर डाउनलोड' : 'Download on Wi-Fi only';
  String get upToDate => isMr ? 'अ‍ॅप अद्ययावत आहे' : 'You are up to date';
}
