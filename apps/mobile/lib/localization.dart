import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const supportedAppLocales = <Locale>[
  Locale('en'), Locale('hi'), Locale('gu'), Locale('mr'),
  Locale('pa'), Locale('bn'), Locale('ta'), Locale('kn'),
];

const appLanguageNames = <String, String>{
  'en': 'English', 'hi': 'हिन्दी', 'gu': 'ગુજરાતી', 'mr': 'मराठी',
  'pa': 'ਪੰਜਾਬੀ', 'bn': 'বাংলা', 'ta': 'தமிழ்', 'kn': 'ಕನ್ನಡ',
};

final ValueNotifier<Locale> appLocale = ValueNotifier(const Locale('en'));

Future<void> loadAppLocale() async {
  final prefs = await SharedPreferences.getInstance();
  final code = prefs.getString('app_language') ?? 'en';
  appLocale.value = supportedAppLocales.firstWhere(
    (locale) => locale.languageCode == code,
    orElse: () => const Locale('en'),
  );
}

Future<void> setAppLocale(Locale locale) async {
  if (!supportedAppLocales.any((item) => item.languageCode == locale.languageCode)) return;
  appLocale.value = locale;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('app_language', locale.languageCode);
}

const _translations = <String, Map<String, String>>{
  'hi': {
    'Office':'कार्यालय','Bills':'बिल','Members':'सदस्य','Complaints':'शिकायतें','More':'और','Visitors':'आगंतुक','Notices':'सूचनाएँ','Voting':'मतदान','Visitor Entry':'आगंतुक प्रविष्टि','Guard':'गार्ड','Society office':'सोसायटी कार्यालय','Member':'सदस्य','Logout':'लॉग आउट','Log out?':'लॉग आउट करें?','Yes':'हाँ','No':'नहीं','Language':'भाषा','Choose language':'भाषा चुनें','Login with mobile number':'मोबाइल नंबर से लॉगिन करें','Enter the OTP':'OTP दर्ज करें','Mobile number':'मोबाइल नंबर','Send OTP':'OTP भेजें','Login':'लॉगिन','Change number':'नंबर बदलें','Try again':'फिर कोशिश करें',
  },
  'gu': {
    'Office':'ઓફિસ','Bills':'બિલ','Members':'સભ્યો','Complaints':'ફરિયાદો','More':'વધુ','Visitors':'મુલાકાતીઓ','Notices':'નોટિસ','Voting':'મતદાન','Visitor Entry':'મુલાકાતીની નોંધ','Guard':'સિક્યુરિટી ગાર્ડ','Society office':'સોસાયટી ઓફિસ','Member':'સભ્ય','Logout':'લોગઆઉટ','Log out?':'લોગઆઉટ કરવું છે?','Yes':'હા','No':'ના','Language':'ભાષા','Choose language':'ભાષા પસંદ કરો','Login with mobile number':'મોબાઇલ નંબરથી લોગિન કરો','Enter the OTP':'OTP દાખલ કરો','Mobile number':'મોબાઇલ નંબર','Send OTP':'OTP મોકલો','Login':'લોગિન','Change number':'નંબર બદલો','Try again':'ફરી પ્રયાસ કરો',
  },
  'mr': {
    'Office':'कार्यालय','Bills':'बिले','Members':'सदस्य','Complaints':'तक्रारी','More':'अधिक','Visitors':'अभ्यागत','Notices':'सूचना','Voting':'मतदान','Visitor Entry':'अभ्यागत नोंद','Guard':'सुरक्षा रक्षक','Society office':'सोसायटी कार्यालय','Member':'सदस्य','Logout':'बाहेर पडा','Log out?':'बाहेर पडायचे?','Yes':'होय','No':'नाही','Language':'भाषा','Choose language':'भाषा निवडा','Login with mobile number':'मोबाइल क्रमांकाने लॉगिन करा','Enter the OTP':'OTP प्रविष्ट करा','Mobile number':'मोबाइल क्रमांक','Send OTP':'OTP पाठवा','Login':'लॉगिन','Change number':'क्रमांक बदला','Try again':'पुन्हा प्रयत्न करा',
  },
  'pa': {
    'Office':'ਦਫ਼ਤਰ','Bills':'ਬਿੱਲ','Members':'ਮੈਂਬਰ','Complaints':'ਸ਼ਿਕਾਇਤਾਂ','More':'ਹੋਰ','Visitors':'ਮਹਿਮਾਨ','Notices':'ਸੂਚਨਾਵਾਂ','Voting':'ਵੋਟਿੰਗ','Visitor Entry':'ਮਹਿਮਾਨ ਐਂਟਰੀ','Guard':'ਗਾਰਡ','Society office':'ਸੋਸਾਇਟੀ ਦਫ਼ਤਰ','Member':'ਮੈਂਬਰ','Logout':'ਲੌਗ ਆਉਟ','Log out?':'ਲੌਗ ਆਉਟ ਕਰਨਾ ਹੈ?','Yes':'ਹਾਂ','No':'ਨਹੀਂ','Language':'ਭਾਸ਼ਾ','Choose language':'ਭਾਸ਼ਾ ਚੁਣੋ','Login with mobile number':'ਮੋਬਾਈਲ ਨੰਬਰ ਨਾਲ ਲੌਗ ਇਨ ਕਰੋ','Enter the OTP':'OTP ਦਰਜ ਕਰੋ','Mobile number':'ਮੋਬਾਈਲ ਨੰਬਰ','Send OTP':'OTP ਭੇਜੋ','Login':'ਲੌਗ ਇਨ','Change number':'ਨੰਬਰ ਬਦਲੋ','Try again':'ਦੁਬਾਰਾ ਕੋਸ਼ਿਸ਼ ਕਰੋ',
  },
  'bn': {
    'Office':'অফিস','Bills':'বিল','Members':'সদস্য','Complaints':'অভিযোগ','More':'আরও','Visitors':'দর্শনার্থী','Notices':'বিজ্ঞপ্তি','Voting':'ভোটদান','Visitor Entry':'দর্শনার্থী প্রবেশ','Guard':'নিরাপত্তারক্ষী','Society office':'সোসাইটি অফিস','Member':'সদস্য','Logout':'লগ আউট','Log out?':'লগ আউট করবেন?','Yes':'হ্যাঁ','No':'না','Language':'ভাষা','Choose language':'ভাষা নির্বাচন করুন','Login with mobile number':'মোবাইল নম্বর দিয়ে লগ ইন করুন','Enter the OTP':'OTP লিখুন','Mobile number':'মোবাইল নম্বর','Send OTP':'OTP পাঠান','Login':'লগ ইন','Change number':'নম্বর পরিবর্তন','Try again':'আবার চেষ্টা করুন',
  },
  'ta': {
    'Office':'அலுவலகம்','Bills':'கட்டணங்கள்','Members':'உறுப்பினர்கள்','Complaints':'புகார்கள்','More':'மேலும்','Visitors':'வருகையாளர்கள்','Notices':'அறிவிப்புகள்','Voting':'வாக்குப்பதிவு','Visitor Entry':'வருகையாளர் பதிவு','Guard':'காவலர்','Society office':'சங்க அலுவலகம்','Member':'உறுப்பினர்','Logout':'வெளியேறு','Log out?':'வெளியேறவா?','Yes':'ஆம்','No':'இல்லை','Language':'மொழி','Choose language':'மொழியைத் தேர்ந்தெடுக்கவும்','Login with mobile number':'மொபைல் எண்ணில் உள்நுழைக','Enter the OTP':'OTP உள்ளிடவும்','Mobile number':'மொபைல் எண்','Send OTP':'OTP அனுப்பு','Login':'உள்நுழை','Change number':'எண்ணை மாற்று','Try again':'மீண்டும் முயற்சிக்கவும்',
  },
  'kn': {
    'Office':'ಕಚೇರಿ','Bills':'ಬಿಲ್‌ಗಳು','Members':'ಸದಸ್ಯರು','Complaints':'ದೂರುಗಳು','More':'ಇನ್ನಷ್ಟು','Visitors':'ಭೇಟಿದಾರರು','Notices':'ಸೂಚನೆಗಳು','Voting':'ಮತದಾನ','Visitor Entry':'ಭೇಟಿದಾರರ ನೋಂದಣಿ','Guard':'ಕಾವಲುಗಾರ','Society office':'ಸೊಸೈಟಿ ಕಚೇರಿ','Member':'ಸದಸ್ಯ','Logout':'ಲಾಗ್ ಔಟ್','Log out?':'ಲಾಗ್ ಔಟ್ ಆಗಬೇಕೆ?','Yes':'ಹೌದು','No':'ಇಲ್ಲ','Language':'ಭಾಷೆ','Choose language':'ಭಾಷೆಯನ್ನು ಆಯ್ಕೆಮಾಡಿ','Login with mobile number':'ಮೊಬೈಲ್ ಸಂಖ್ಯೆಯಿಂದ ಲಾಗಿನ್ ಮಾಡಿ','Enter the OTP':'OTP ನಮೂದಿಸಿ','Mobile number':'ಮೊಬೈಲ್ ಸಂಖ್ಯೆ','Send OTP':'OTP ಕಳುಹಿಸಿ','Login':'ಲಾಗಿನ್','Change number':'ಸಂಖ್ಯೆ ಬದಲಿಸಿ','Try again':'ಮತ್ತೆ ಪ್ರಯತ್ನಿಸಿ',
  },
};

String tr(BuildContext context, String english) {
  final language = Localizations.localeOf(context).languageCode;
  return _translations[language]?[english] ?? english;
}
