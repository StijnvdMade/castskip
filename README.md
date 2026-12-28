# CastSkip voor Android

CastSkip 0.2.0 bedient de gewone overslaanknop van een **bestaande** YouTube-sessie op je eigen Chromecast. Het gebruikt Cast V2 op je wifi-netwerk en de ongedocumenteerde YouTube Lounge-API via internet. Er is geen eigen server, login, root of Python nodig.

**Experimenteel.** Een skipsignaal vereist `onAdStateChange` met expliciet `isSkipEnabled=true`. Een verzonden verzoek telt pas bij HTTP 2xx. Er is geen betrouwbaar bewijs van het resultaat op de tv. Controleer dit zelf. De werking op een Chromecast v3 en op OxygenOS 16 is nog niet aangetoond.

## APK op je OnePlus 11

1. Open ingelogd [Android APK in GitHub Actions](https://github.com/StijnvdMade/castskip/actions/workflows/android.yml). Kies een geslaagde run op main of kies **Run workflow** op main.
2. Tik in de samenvatting op **Download CastSkip…apk** of kies onder **Artifacts** het ARM64-bestand. De workflow uploadt één APK zonder zip. Na 14 dagen vervalt dit artifact. [Pre-releases](https://github.com/StijnvdMade/castskip/releases) bieden een tweede download als GitHub het publiceren toestaat.
3. Open de APK op je telefoon. Geef alleen de gebruikte browser of bestandsbeheerder tijdelijk toestemming voor het installeren van onbekende apps. Trek dit na installatie weer in.
4. Gebruik bij voorkeur de **release** met vaste handtekening voor blijvend gebruik. De aparte **test**-versie heeft een tijdelijke sleutel en kan naast de release staan. Neem de onderstaande updatebeperkingen door.

## Eerste meting

- Zet telefoon en Chromecast op hetzelfde vertrouwde netwerk. Gastnetwerken, clientisolatie of VPN kunnen lokale toegang blokkeren.
- Start YouTube op de Chromecast. Tik in CastSkip op **Chromecast** en controleer het IPv4-adres. Standaard is dit `10.0.0.2`. Alleen privé-adressen binnen 10/8, 172.16/12 en 192.168/16 zijn toegestaan.
- Zet eerst **Diagnosemodus** aan en tik op **Start monitor**. Geef toestemming voor meldingen. Diagnose schakelt automatisch overslaan uit en blokkeert ook handmatige opdrachten. Kijk of de logregel met `isSkipEnabled=true` samenvalt met de echte knop op de tv.
- Zet diagnose uit en wacht op een **nieuw** signaal voor **Nu overslaan** of de actie **Overslaan** in de melding. Automatisch overslaan is standaard uit. Test het pas na de handmatige controle.
- **Stop** in de melding of **Stop monitor** beëindigt alleen CastSkip. De app start of stopt geen Cast-app, wijzigt geen wachtrij en verstuurt geen play-, pause- of seek-opdrachten.
- Het logboek bewaart maximaal 40 regels in het geheugen. Kopiëren plaatst ze op het systeemklembord. Er is geen uploadfunctie. Instellingen werken offline, voor een Lounge-sessie is internet nodig.

### OxygenOS 16 en Android 16

Ga via **Instellingen → Android-instellingen** naar de app-info. Sta meldingen en zo nodig onder **Batterijgebruik** achtergrondactiviteit toe. De benamingen verschillen per firmware. Eventueel kun je CastSkip in Recente apps vergrendelen. Bij een actieve monitor gebruikt Android een `connectedDevice`-voorgrondservice. De wake- en wifi-lock kosten energie. Stop de monitor na gebruik. Android kan de melding verbergen of de service beëindigen. Geforceerd stoppen en opnieuw opstarten van de telefoon vereisen opnieuw **Start monitor**.

Op Android 16 met target 36 is lokale netwerkbescherming opt-in. Bij een ingeschakelde experimentele LAN-blokkade kan de verbinding mislukken. Voor target 37 moet de nieuwe LAN-toestemming eerst worden geïmplementeerd en getest. Zie [Android LAN](https://developer.android.com/privacy-and-security/local-network-permission) en [servicevereisten](https://developer.android.com/develop/background-work/services/fgs/service-types#connected-device).

## Bouwen op Windows

Gebruik Flutter stable **3.50.4** met Dart 3.14.4, JDK 21, Android SDK 36, Build Tools 36.0.0 en NDK 28.2.13676358. De Gradle 9.5.0-wrapper, AGP 9.3.1 en pubspec.lock staan in de repository. Het minimale Android-niveau is API 24. Andere Android-architecturen vereisen een geschikte lokale build. Er is nog geen iOS-app.

```powershell
flutter doctor -v
flutter doctor --android-licenses
flutter devices
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter run
flutter build apk --debug --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Met USB-foutopsporing en een vertrouwde computer kun je ook `adb install -r pad\naar\CastSkip.apk` gebruiken. Bij handtekeningconflicten moet je de oorspronkelijke sleutel terugvinden. Verwijder de bestaande app alleen als je het verlies van de lokale instellingen accepteert.

## Vaste ondertekening en updates

De release gebruikt `nl.steen.castskip`. Een eerdere installatie kan alleen worden bijgewerkt met dezelfde sleutel, hetzelfde pakket en een passend hoger buildnummer. De historische sleutel is niet meegeleverd. De debugversie en de geoptimaliseerde test-APK met debughandtekening gebruiken bewust `nl.steen.castskip.test`. GitHub-runners genereren nieuwe debugkeys. Tussen testruns kan herinstallatie nodig zijn en de release neemt testgegevens niet over.

Gebruik een bestaande keystore als je die hebt. Maak anders **eenmalig** een eigen sleutel buiten de repository, bewaar sleutel en wachtwoord in een veilige back-up en wissel niet per versie. Voorbeeld met interactieve wachtwoordvraag in PowerShell, voor een nieuwe sleutel met dezelfde store- en key-wachtwoorden:

```powershell
$key = Join-Path $HOME 'castskip.p12'
keytool -genkeypair -storetype PKCS12 -keystore $key -alias castskip -keyalg RSA -keysize 3072 -validity 10000
[Convert]::ToBase64String([IO.File]::ReadAllBytes($key)) | Set-Clipboard
```

Vul bij [Settings → Secrets and variables → Actions](https://github.com/StijnvdMade/castskip/settings/secrets/actions) vier **repository secrets** in. Maak geen gewone Actions-variabelen met geheimen.

| Secret | Waarde |
|---|---|
| `CASTSKIP_KEYSTORE_BASE64` | Volledige base64-inhoud van de keystore. Wis daarna het klembord en de geschiedenis. |
| `CASTSKIP_STORE_PASSWORD` | Keystore-wachtwoord |
| `CASTSKIP_KEY_ALIAS` | Alias van je sleutel, in het voorbeeld `castskip` |
| `CASTSKIP_KEY_PASSWORD` | Sleutelwachtwoord |

Op main en bij een passende versietag zoals `v0.2.0` gebruikt de workflow deze secrets. Een gedeeltelijke configuratie of fout wachtwoord laat de build falen. Zonder secrets of bij pull requests wordt de aparte test-APK gebouwd met expliciet `CASTSKIP_TEST_APK=true` en AOT-compilatie. Bescherm main en versietags tegen onvertrouwde wijzigingen. Houd bij een privérepository rekening met de inbegrepen GitHub Actions-minuten. Er is geen betaalde dienst vereist.

Voor lokale releases stel je `CASTSKIP_KEYSTORE_PATH` in op het absolute pad en lever je de drie andere waarden via de procesomgeving aan. Gebruik `flutter build apk --release --target-platform android-arm64 --build-number 1001` met een voor jouw installatie passend nummer. Resultaat bij geldige ondertekening is `build/app/outputs/flutter-apk/app-release.apk`. Zonder sleutel is een lokale release niet ondertekend. Commit nooit je sleutel of geheime waarden.

CI gebruikt `1000 + github.run_number`. Elke nieuwe run krijgt een hoger nummer. Een heruitvoering van dezelfde run behoudt het nummer. Hernoem of vervang de workflow niet zonder de teller te controleren. Het artifact bevat versie, buildnummer, variant en commit. De publicatiestap mag mislukken bij onvoldoende rechten zonder dat het Actions-artifact verloren gaat.

## Technische informatie

- [Protocol, privacy en probleemoplossing](docs/PROTOCOL.md)
- [Testmatrix en praktijkproef op Chromecast](docs/TESTPLAN.md)
- [Wijzigingen](CHANGELOG.md) en [ontwikkelafspraken](AGENTS.md)

De bestanden in `reference/` en de [oorspronkelijke overdracht](CODEX_PROMPT.md) zijn bewaard als historische informatie. Ze maken geen deel uit van de Android-app.
