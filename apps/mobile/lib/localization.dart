import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const supportedAppLocales = <Locale>[
  Locale('en'), Locale('hi'), Locale('gu'), Locale('mr'),
];

const appLanguageNames = <String, String>{
  'en': 'English', 'hi': 'हिन्दी', 'gu': 'ગુજરાતી', 'mr': 'मराठी',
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
    "Maintenance": "रखरखाव",
    "Pay": "भुगतान करें",
    "via UPI": "UPI से",
    "Already paid? Enter UTR": "पहले भुगतान किया? UTR दर्ज करें",
    "Online UPI payments are not set up by the society yet. Please contact the office.": "सोसायटी ने अभी ऑनलाइन UPI भुगतान शुरू नहीं किया है। कृपया कार्यालय से संपर्क करें।",
    "Poll published.": "मतदान प्रकाशित हो गया।",
    "No bills yet.": "अभी कोई बिल नहीं है।",
    "Bill": "बिल",
    "Total": "कुल",
    "Paid": "भुगतान किया",
    "Due": "बाकी",
    "Due date:": "अंतिम तारीख:",
    "Enter the UTR / UPI reference": "UTR / UPI संदर्भ दर्ज करें",
    "Copy": "कॉपी करें",
    "OK": "ठीक है",
    "Guest pass": "अतिथि पास",
    "Send this code to your guest to show at the gate:": "गेट पर दिखाने के लिए यह कोड अपने अतिथि को भेजें:",
    "Deny": "अस्वीकार करें",
    "Approve": "मंज़ूर करें",
    "No visitors yet.": "अभी कोई आगंतुक नहीं है।",
    "No notices right now.": "अभी कोई सूचना नहीं है।",
    "Create poll": "मतदान बनाएँ",
    "Add option": "विकल्प जोड़ें",
    "Publish poll": "मतदान प्रकाशित करें",
    "Close poll": "मतदान बंद करें",
    "No polls yet.": "अभी कोई मतदान नहीं है।",
    "Open": "खुला",
    "Closed": "बंद",
    "Upcoming": "आगामी",
    "Submit your vote?": "अपना वोट जमा करें?",
    "Your vote has been recorded.": "आपका वोट दर्ज हो गया है।",
    'Office':'कार्यालय','Bills':'बिल','Members':'सदस्य','Complaints':'शिकायतें','More':'और','Visitors':'आगंतुक','Notices':'सूचनाएँ','Voting':'मतदान','Visitor Entry':'आगंतुक प्रविष्टि','Guard':'गार्ड','Society office':'सोसायटी कार्यालय','Member':'सदस्य','Logout':'लॉग आउट','Log out?':'लॉग आउट करें?','Yes':'हाँ','No':'नहीं','Language':'भाषा','Choose language':'भाषा चुनें','Login with mobile number':'मोबाइल नंबर से लॉगिन करें','Enter the OTP':'OTP दर्ज करें','Mobile number':'मोबाइल नंबर','Send OTP':'OTP भेजें','Login':'लॉगिन','Change number':'नंबर बदलें','Try again':'फिर कोशिश करें',
  },
  'gu': {
    "Maintenance": "મેન્ટેનન્સ",
    "Pay": "ચૂકવો",
    "via UPI": "UPI દ્વારા",
    "Already paid? Enter UTR": "પહેલેથી ચૂકવ્યું છે? UTR દાખલ કરો",
    "Online UPI payments are not set up by the society yet. Please contact the office.": "સોસાયટીએ હજી ઓનલાઈન UPI ચુકવણી શરૂ કરી નથી. કૃપા કરીને ઓફિસનો સંપર્ક કરો.",
    "Poll published.": "મતદાન પ્રકાશિત થયું.",
    "No bills yet.": "હજુ કોઈ બિલ નથી.",
    "Bill": "બિલ",
    "Total": "કુલ",
    "Paid": "ચૂકવેલ",
    "Due": "બાકી",
    "Due date:": "છેલ્લી તારીખ:",
    "Enter the UTR / UPI reference": "UTR / UPI રેફરન્સ દાખલ કરો",
    "Copy": "કૉપી કરો",
    "OK": "બરાબર",
    "Guest pass": "મહેમાન પાસ",
    "Send this code to your guest to show at the gate:": "ગેટ પર બતાવવા માટે આ કોડ તમારા મહેમાનને મોકલો:",
    "Deny": "નકારો",
    "Approve": "મંજૂર કરો",
    "No visitors yet.": "હજુ કોઈ મુલાકાતી નથી.",
    "No notices right now.": "હાલમાં કોઈ નોટિસ નથી.",
    "Create poll": "મતદાન બનાવો",
    "Add option": "વિકલ્પ ઉમેરો",
    "Publish poll": "મતદાન પ્રકાશિત કરો",
    "Close poll": "મતદાન બંધ કરો",
    "No polls yet.": "હજુ કોઈ મતદાન નથી.",
    "Open": "ચાલુ",
    "Closed": "બંધ",
    "Upcoming": "આગામી",
    "Submit your vote?": "તમારો મત મોકલવો છે?",
    "Your vote has been recorded.": "તમારો મત નોંધાઈ ગયો છે.",
    'Office':'ઓફિસ','Bills':'બિલ','Members':'સભ્યો','Complaints':'ફરિયાદો','More':'વધુ','Visitors':'મુલાકાતીઓ','Notices':'નોટિસ','Voting':'મતદાન','Visitor Entry':'મુલાકાતીની નોંધ','Guard':'સિક્યુરિટી ગાર્ડ','Society office':'સોસાયટી ઓફિસ','Member':'સભ્ય','Logout':'લોગઆઉટ','Log out?':'લોગઆઉટ કરવું છે?','Yes':'હા','No':'ના','Language':'ભાષા','Choose language':'ભાષા પસંદ કરો','Login with mobile number':'મોબાઇલ નંબરથી લોગિન કરો','Enter the OTP':'OTP દાખલ કરો','Mobile number':'મોબાઇલ નંબર','Send OTP':'OTP મોકલો','Login':'લોગિન','Change number':'નંબર બદલો','Try again':'ફરી પ્રયાસ કરો',
  },
  'mr': {
    "Maintenance": "देखभाल",
    "Pay": "भरा",
    "via UPI": "UPI द्वारे",
    "Already paid? Enter UTR": "आधीच भरले? UTR टाका",
    "Online UPI payments are not set up by the society yet. Please contact the office.": "सोसायटीने अद्याप ऑनलाइन UPI पेमेंट सुरू केलेले नाही. कृपया कार्यालयाशी संपर्क साधा.",
    "Poll published.": "मतदान प्रकाशित झाले.",
    "No bills yet.": "अद्याप कोणतेही बिल नाही.",
    "Bill": "बिल",
    "Total": "एकूण",
    "Paid": "भरले",
    "Due": "बाकी",
    "Due date:": "अंतिम तारीख:",
    "Enter the UTR / UPI reference": "UTR / UPI संदर्भ टाका",
    "Copy": "कॉपी करा",
    "OK": "ठीक आहे",
    "Guest pass": "पाहुणे पास",
    "Send this code to your guest to show at the gate:": "गेटवर दाखवण्यासाठी हा कोड पाहुण्याला पाठवा:",
    "Deny": "नाकारा",
    "Approve": "मंजूर करा",
    "No visitors yet.": "अद्याप कोणी अभ्यागत नाही.",
    "No notices right now.": "सध्या कोणतीही सूचना नाही.",
    "Create poll": "मतदान तयार करा",
    "Add option": "पर्याय जोडा",
    "Publish poll": "मतदान प्रकाशित करा",
    "Close poll": "मतदान बंद करा",
    "No polls yet.": "अद्याप मतदान नाही.",
    "Open": "सुरू",
    "Closed": "बंद",
    "Upcoming": "आगामी",
    "Submit your vote?": "तुमचे मत नोंदवायचे?",
    "Your vote has been recorded.": "तुमचे मत नोंदवले गेले आहे.",
    'Office':'कार्यालय','Bills':'बिले','Members':'सदस्य','Complaints':'तक्रारी','More':'अधिक','Visitors':'अभ्यागत','Notices':'सूचना','Voting':'मतदान','Visitor Entry':'अभ्यागत नोंद','Guard':'सुरक्षा रक्षक','Society office':'सोसायटी कार्यालय','Member':'सदस्य','Logout':'बाहेर पडा','Log out?':'बाहेर पडायचे?','Yes':'होय','No':'नाही','Language':'भाषा','Choose language':'भाषा निवडा','Login with mobile number':'मोबाइल क्रमांकाने लॉगिन करा','Enter the OTP':'OTP प्रविष्ट करा','Mobile number':'मोबाइल क्रमांक','Send OTP':'OTP पाठवा','Login':'लॉगिन','Change number':'क्रमांक बदला','Try again':'पुन्हा प्रयत्न करा',
  },
};

String tr(BuildContext context, String english) {
  final language = Localizations.localeOf(context).languageCode;
  return _translations[language]?[english] ?? english;
}
