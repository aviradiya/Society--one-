# DigiNest: Google Play Store પર અપલોડ

## `.aab` ફાઇલ ક્યાંથી મળે

`main` પર દરેક push પછી **DigiNest Android CI** આ ક્રમમાં ચાલે છે:

1. `flutter analyze` (warning આવે તો build અટકે)
2. `flutter test` (એક પણ ટેસ્ટ fail થાય તો build અટકે)
3. APK (ફોનમાં સીધું install કરવા)
4. **Signed `.aab`** (Play Store માટે), કાયમી DigiNest key થી sign થયેલું

`.aab` ફાઇલ: GitHub → **Actions** → છેલ્લો લીલો **DigiNest Android CI** run → નીચે **Artifacts** →
`diginest-play-store-aab` (zip ખોલતાં `diginest-<run number>.aab`). 90 દિવસ સુધી રહે છે.

CI દરેક build માં આ પણ ચકાસે છે (એક પણ ખોટું હોય તો build નિષ્ફળ):
- `minSdk` 24 (Android 7.0+) અને `targetSdk` 36 (Google Play ની target API)
- INTERNET અને CAMERA permission હાજર, app debuggable નથી
- `.aab` અને APK બંને કાયમી DigiNest upload key (SHA-256 `70:2F:…:87:5D`) થી sign થયેલા

Log માં upload key નો SHA-1 / SHA-256 છપાય છે.

## Keystore (sign કરવાની key)

- GitHub secret `ANDROID_SIGNING_KEY` માં પહેલેથી કાયમી key છે. ફોર્મેટ: `પાસવર્ડ:base64-keystore`.
- Alias: `societyone`. Store password અને key password એક જ છે.
- Play Console માં **Play App Signing** ચાલુ રાખો (default). ત્યારે આ key **upload key** બને છે; ફોનમાં જતી app ને Google પોતાની key થી sign કરે છે.
- GitHub secret ફરી વાંચી શકાતું નથી. Keystore ની મૂળ ફાઇલ અને પાસવર્ડ સુરક્ષિત જગ્યાએ (દા.ત. Google Drive નું ખાનગી ફોલ્ડર + પાસવર્ડ મેનેજર) રાખો.
- Key ખોવાઈ જાય તો: Play Console → **Test and release → App integrity → App signing → Request upload key reset**. નવી key બનાવી secret બદલવું પડે.

### નવી key બનાવવી (ફક્ત જરૂર પડે ત્યારે, કમ્પ્યુટર પર)

```bash
keytool -genkeypair -v -keystore societyone.jks -alias societyone \
  -keyalg RSA -keysize 2048 -validity 10000
# બંને પાસવર્ડ એક જ રાખો. પછી secret માટે:
printf '%s:%s' 'તમારો-પાસવર્ડ' "$(base64 -w0 societyone.jks)"
```
આ આખું લખાણ GitHub → Settings → Secrets and variables → Actions → `ANDROID_SIGNING_KEY` માં મૂકો.

## Play Console માં પહેલી વાર

1. Play Console → **Create app** → નામ `DigiNest`, App, Free.
2. **Test and release → Testing → Internal testing → Create new release**.
3. Play App Signing સ્વીકારો, પછી `.aab` અપલોડ કરો. Release notes લખી **Save → Review → Start rollout**.
4. **App content** ભરો: Privacy policy URL, Data safety (ફોન નંબર, નામ, મુલાકાતીનો ફોટો, push token), Ads = No, Target audience 18+, Content rating.
5. **Store listing**: ટૂંકું/લાંબું વર્ણન, 512×512 આઇકન, 1024×500 feature graphic, ઓછામાં ઓછા 2 ફોન screenshots.
6. નવા personal developer account માટે Google ઓછામાં ઓછા 12 testers સાથે 14 દિવસનું **closed testing** માંગે છે; પછી જ Production માં જવાય.

## Firebase OTP માટે ખૂબ જરૂરી

Play App Signing પછી ફોનમાંની app Google ની key થી sign થાય છે. તેથી:
Play Console → **App integrity → App signing** માંથી **App signing key** ના SHA-1 અને SHA-256 કોપી કરી
Firebase Console → Project settings → Android app (`com.societyone.society_one`) → **Add fingerprint** માં ઉમેરો.
CI log માં છપાતી upload key ના fingerprint પણ ઉમેરો. આ ન કરો તો Play માંથી install કરેલી app માં OTP login નિષ્ફળ જઈ શકે.

## દરેક નવા version વખતે

- Version code આપોઆપ GitHub run number થી વધે છે, એટલે દર વખતે નવી `.aab` સ્વીકારાશે.
- દેખાતું version (`0.1.0`) બદલવું હોય તો `apps/mobile/pubspec.yaml` માં `version:` બદલો.
