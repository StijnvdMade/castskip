# CastSkip voor Android

CastSkip 0.6.1 bedient de gewone overslaanknop van een **bestaande** YouTube-sessie op je eigen Chromecast. Het gebruikt Cast V2 op je wifi-netwerk en de ongedocumenteerde YouTube Lounge-API via internet. Er is geen eigen server, login, root of Python nodig.

**Experimenteel.** Een skipsignaal vereist `onAdStateChange` met expliciet `isSkipEnabled=true`. Een verzonden verzoek telt pas bij HTTP 2xx. Er is geen betrouwbaar bewijs van het resultaat op de tv. Controleer dit zelf. De werking op een Chromecast v3 en op OxygenOS 16 is nog niet aangetoond.

## APK op je OnePlus 11

1. Open ingelogd [Android APK in GitHub Actions](https://github.com/StijnvdMade/castskip/actions/workflows/android.yml). Kies een geslaagde run op main of kies **Run workflow** op main.
2. Tik in de samenvatting op **Download CastSkip…apk** of kies onder **Artifacts** het ARM64-bestand. De workflow uploadt één APK zonder zip. Na 14 dagen vervalt dit artifact. [Pre-releases](https://github.com/StijnvdMade/castskip/releases) bieden een tweede download als GitHub het publiceren toestaat.
3. Open de APK op je telefoon. Geef alleen de gebruikte browser of bestandsbeheerder tijdelijk toestemming voor het installeren van onbekende apps. Trek dit na installatie weer in.
4. Gebruik bij voorkeur de **release** met vaste handtekening voor blijvend gebruik. De aparte **test**-versie heeft een tijdelijke sleutel en kan naast de release staan. Neem de onderstaande updatebeperkingen door.

## Eerste meting

- Zet telefoon en Chromecast op hetzelfde vertrouwde netwerk. Gastnetwerken, clientisolatie of VPN kunnen lokale toegang blokkeren.
- Tik op **Chromecast zoeken**. Android zoekt zes seconden via mDNS. Kies je eigen apparaat op naam en IP. Ontbreekt het in de lijst? Tik op **Chromecast** om het IPv4-adres handmatig in te voeren. Standaard staat hier `10.0.0.2`. Start daarna YouTube op die Chromecast. Alleen privé-adressen binnen 10/8, 172.16/12 en 192.168/16 zijn toegestaan.
- Zet eerst **Diagnosemodus** aan en tik op **Start monitor**. Geef toestemming voor meldingen. Diagnose schakelt automatisch overslaan uit en blokkeert ook handmatige opdrachten. Kijk of de logregel met `isSkipEnabled=true` samenvalt met de echte knop op de tv.
- Zet diagnose uit en wacht op een **nieuw** signaal voor **Skipknop gebruiken** of de actie **Overslaan** in de melding. Automatisch overslaan is standaard uit. Test het pas na de handmatige controle.
- **Stop** in de melding of **Stop monitor** beëindigt alleen CastSkip. De app start of stopt geen Cast-app. In de standaardmodus blijft de wachtrij ongemoeid.
- Het logboek bewaart maximaal 40 regels in het geheugen. Kopiëren plaatst ze op het systeemklembord. Er is geen uploadfunctie. Instellingen werken offline, voor een Lounge-sessie is internet nodig.

## Mediabediening

Na het koppelen verschijnt op het hoofdscherm de bediening van de actieve YouTube-sessie. CastSkip toont de videotitel uit de sessie boven de tijdlijn. Ontbreekt die terwijl de bediening zichtbaar is, dan kan de app de video-ID via HTTPS naar YouTube oEmbed sturen om de openbare titel op te vragen. Bij een privévideo of een storing blijft de bediening bruikbaar. De titel wordt niet op schijf of in het logboek bewaard.

Zet diagnose uit om de knoppen te gebruiken. Met de tijdlijn kun je naar een positie springen. Je kunt ook tien seconden terug of vooruit, afspelen, pauzeren en de vorige of volgende video opvragen. De wachtrij van de ontvanger bepaalt of die laatste twee opdrachten effect hebben. De tijdlijn vereist een recente, doorzoekbare video met bekende duur.

Gebruik de volumeschuif en de luidsprekerknop voor het volume en dempen van de **Chromecast**. De ontvanger moet een regelbaar volume melden. De schuifbalken versturen pas bij loslaten een opdracht. Tijdens een herkend reclameblok blijft alleen de volumebediening beschikbaar in dit paneel.

**Resolutie.** Voor de bestaande YouTube-sessie is geen betrouwbare Lounge-opdracht gevonden om 1080p als standaard af te dwingen. Waar de ontvanger dit aanbiedt kun je de kwaliteit in de YouTube-speler via **Instellingen → Kwaliteit** kiezen. Beschikbaarheid hangt onder meer af van de video en het apparaat. Zie [YouTube Help](https://support.google.com/youtube/answer/91449?hl=nl).

## Updates en links

Onderaan **Instellingen** staan de geïnstalleerde versie, het buildnummer, de [GitHub-repository](https://github.com/StijnvdMade/castskip), [releases](https://github.com/StijnvdMade/castskip/releases) en het LinkedIn-profiel van Stijn van der Made. Bij het openen en hervatten controleert CastSkip standaard maximaal eens per zes uur de openbare releases van deze repository. GitHub ziet je IP-adres. Er worden geen Cast-gegevens of tokens meegestuurd. Je kunt de controle uitzetten of zelf starten met **Controleer op updates**.

De app toont een melding op het hoofdscherm bij een hoger buildnummer met een ARM64-APK, inclusief pre-releases. Tik erop om de bijbehorende GitHub-pagina te openen. De installatie gebeurt altijd door jou. Let op de variant en ondertekening voor je installeert.

## Afspeelopties

Open **Afspeelopties** op het hoofdscherm of tik rechtsboven op **Instellingen**. De extra functies staan standaard uit. Je kunt ze tijdens het kijken aanpassen. De keuzes worden lokaal bewaard. Zet diagnose uit om deze opties te bedienen.

### Alleen SponsorBlock op een tablet

1. Kies **Alleen SponsorBlock** onder **Instellingen**. Deze modus is bedoeld voor bijvoorbeeld YouTube Premium op een gedeelde tablet. De app werkt los van Home Assistant.
2. Selecteer de categorieën die je in video's wilt overslaan. Standaard is Sponsoring geselecteerd. In deze modus blijft minimaal één categorie gekozen.
3. Kies de Chromecast en tik op **Start monitor**. De tablet moet de Chromecast via het lokale netwerk kunnen bereiken en internet hebben voor Lounge en SponsorBlock.

Het vereenvoudigde scherm toont de monitor, ontvanger, categorieën en het aantal verzonden segmentverzoeken. Alleen een titel uit de sessie zelf kan hier verschijnen. Gewone advertentieverzoeken, herladen, correcties, Autoplay, handmatige media- en volumebediening en de overslaanknop in de melding staan uit. De service kan de afspeelstatus opvragen en naar het einde van een passend SponsorBlock-segment springen. Via **Modus wijzigen** schakel je terug naar je bestaande instellingen. De keuze van categorieën geldt voor beide modi.

### Autoplay

Zet **Afspeelopties → Autoplay** aan om tijdens het afspelen één volgende video klaar te zetten. De Chromecast moet recent hebben gemeld dat er geen volgende video in de wachtrij staat. CastSkip wacht twee seconden op wijzigingen. Herhaalde identieke meldingen starten die wachttijd niet opnieuw.

Een aanbeveling van de ontvanger heeft voorrang. Ontbreekt die, dan kan CastSkip via HTTPS de openbare videopagina van YouTube opvragen, ook op de achtergrond. YouTube ontvangt daarbij je IP-adres en de video-ID. De aanvraag gebruikt geen login of sessiegegevens van de tv. De openbare aanbeveling kan afwijken van je persoonlijke aanbevelingen. De app kiest alleen een expliciete Autoplay-aanbeveling voor een andere video.

De eigen wachtrij heeft voorrang. CastSkip verandert de Autoplay-instelling van YouTube zelf niet. Uitzetten stopt nieuwe toevoegingen en laat een al toegevoegde video staan. Bij ontbrekende wachtrijgegevens, een geblokkeerde pagina of een ontbrekende aanbeveling kan de tv alsnog teruggaan naar **Klaar om te casten**. Bekijk in het logboek de regels met **Autoplay**. Een verzonden verzoek bevestigt nog geen volgende video.

### Herlaadtruc bij reclame

Na het koppelen zijn er twee aparte acties.

- **Skipknop gebruiken** verstuurt alleen `skipAd` als YouTube de knop aanbiedt. De schakelaar **Automatisch overslaan** werkt onafhankelijk van herladen.
- **Video herladen** vraagt dezelfde video aan vanaf de laatst betrouwbare positie, ook met automatisch herladen uit. De knop geeft aan wanneer de positie ontbreekt. **YouTube kan de wachtrij wijzigen of opnieuw reclame tonen.** Gebruik voor de eerste proef een vervangbare wachtrij.

Voor automatisch herladen kies je **Afspeelopties → Herlaadtruc bij reclame**. Kies 1 tot 30 seconden vanaf de eerste actieve reclamemelding. Nieuwe installaties gebruiken 2 seconden. Een eerder opgeslagen keuze blijft geldig. Een gewone skip heeft voorrang. CastSkip herlaadt hoogstens één keer per reclameblok. **Pogingen per minuut** beperkt het aantal herladingen tot 1–5 in de afgelopen 60 seconden, inclusief handmatige pogingen. Er zit minstens drie seconden tussen pogingen.

CastSkip vraagt in de gewone modus ongeveer elke twee seconden de afspeelstatus op, ook op de achtergrond. Bij reclame bevriest de app de tijd van de hoofdvideo. Losse terugvallen naar bijvoorbeeld 0,8 seconde vervangen de bewaarde positie niet. Automatisch herladen vereist een bekende afspeellijst of recente bevestiging dat er geen volgende video is. Bij onzekerheid over de wachtrij blijft de handmatige keuze beschikbaar. Livestreams, gepauzeerde reclame en onbetrouwbare posities blokkeren herladen.

Als de ontvanger de startpositie negeert, mag CastSkip binnen 35 seconden één keer corrigeren. Daarvoor moeten twee afzonderlijke metingen laten zien dat dezelfde video met passende duur te vroeg verder speelt. Je kunt bewust terugzoeken, ook naar het begin. Een handmatige sprong, videowissel, relevante wijziging van de wachtrij of verbindingsverlies annuleert het herstel.

Vergelijk de logregel **Herladen · doel 94 s.** met de tv, in dit voorbeeld 1:34. Bij **Hervatcorrectie** zie je ook de gemeten positie. Na een time-out is het resultaat onzeker. Controleer de tv voordat je verdergaat.

### SponsorBlock

Kies welke delen van de video je wilt overslaan. Alleen **Sponsoring** is vooraf geselecteerd. Je kunt ook eigen promotie, like- en abonneerverzoeken, intro’s, outro’s, vooruitblikken en niet-muzikale delen kiezen. Zonder categorie worden geen segmenten opgehaald. Bij een passend segment vraagt CastSkip de ontvanger naar het einde van dat segment te springen. Eindigt het segment in de laatste drie seconden van de video, dan blijft het hele segment spelen. Dit geldt ook voor Outro en Alleen SponsorBlock. Het logboek vermeldt de doeltijd van een sprong of de reden om de laatste seconden te beschermen. Een ontbrekend segment of een storing bij SponsorBlock laat de gewone monitor doorwerken.

Na inschakelen ontvangt [SponsorBlock](https://sponsor.ajay.app/) via HTTPS je openbare IP-adres, categorieën en de eerste vijf hexadecimale tekens van de SHA-256-hash van de video-ID. De volledige ID wordt lokaal vergeleken. De verkorte hash kan de video nog steeds herkenbaar maken. CastSkip verstuurt geen kijkbevestigingen naar SponsorBlock. De segmentgegevens zijn van de SponsorBlock-gemeenschap onder [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).

Het hoofdscherm telt gewone skipverzoeken, herlaadverzoeken en SponsorBlock-verzoeken apart. Handmatige mediabediening, een hervatcorrectie, Autoplay en statusopvragen tellen niet mee. Controleer het effect van elk verzoek op de tv.

## OxygenOS 16 en Android 16

1. Kijk in **Instellingen → Achtergrondactiviteit** welke batterijbeperking Android meldt. Dit dekt niet alle extra instellingen van OxygenOS.
2. Open **Android-instellingen**. Sta meldingen toe en kies onder **Batterijgebruik** waar beschikbaar **Achtergrondactiviteit toestaan** of **Onbeperkt**. De naam verschilt per firmware. Eventueel kun je CastSkip in Recente apps vergrendelen.
3. Optioneel kun je **Monitor herstellen** aanzetten. Start de monitor daarna opnieuw. Android mag dan een actieve service herstellen nadat het proces is vrijgemaakt. Bij herstel koppelt CastSkip opnieuw met het opgeslagen IP en je instellingen. De oude sessie en tellers vervallen. Android bepaalt of en wanneer dit gebeurt. Na **Stop**, geforceerd stoppen of herstart van de telefoon moet je opnieuw **Start monitor** kiezen.

Tijdens een actieve monitor gebruikt Android een `connectedDevice`-voorgrondservice. De wake- en wifi-lock kosten energie. Stop de monitor na gebruik. CastSkip gebruikt de normale Android-permissie `ACCESS_NETWORK_STATE` om het terugkeren van een verbinding te herkennen. De app leest geen wifi-naam of locatie uit. Bij een tijdelijke netwerkfout probeert de monitor nogmaals de status of gebeurtenissen op te halen. Bij een aanhoudende storing koppelt hij opnieuw.

Een regel **MDX ophalen** staat voor een stap in het koppelen. Bekijk de voorafgaande regel **Opnieuw verbinden** voor het onderdeel, de voor- of achtergrond en de fout. **Nieuwe poll in dezelfde sessie** betekent dat de monitor de bestaande afspeelsessie heeft behouden. Kopieer het logboek vóór je de app afsluit. De laatste 40 regels staan alleen in het geheugen.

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

Op main en bij een passende versietag zoals `v0.6.1` gebruikt de workflow deze secrets. Een gedeeltelijke configuratie of fout wachtwoord laat de build falen. Zonder secrets of bij pull requests wordt de aparte test-APK gebouwd met expliciet `CASTSKIP_TEST_APK=true` en AOT-compilatie. Bescherm main en versietags tegen onvertrouwde wijzigingen. Houd bij een privérepository rekening met de inbegrepen GitHub Actions-minuten. Er is geen betaalde dienst vereist.

Voor lokale releases stel je `CASTSKIP_KEYSTORE_PATH` in op het absolute pad en lever je de drie andere waarden via de procesomgeving aan. Gebruik `flutter build apk --release --target-platform android-arm64 --build-number 1001` met een voor jouw installatie passend nummer. Resultaat bij geldige ondertekening is `build/app/outputs/flutter-apk/app-release.apk`. Zonder sleutel is een lokale release niet ondertekend. Commit nooit je sleutel of geheime waarden.

CI gebruikt `1000 + github.run_number`. Elke nieuwe run krijgt een hoger nummer. Een heruitvoering van dezelfde run behoudt het nummer. Hernoem of vervang de workflow niet zonder de teller te controleren. Het artifact bevat versie, buildnummer, variant en commit. De publicatiestap mag mislukken bij onvoldoende rechten zonder dat het Actions-artifact verloren gaat.

## Technische informatie

- [Protocol, privacy en probleemoplossing](docs/PROTOCOL.md)
- [Testmatrix en praktijkproef op Chromecast](docs/TESTPLAN.md)
- [Wijzigingen](CHANGELOG.md) en [ontwikkelafspraken](AGENTS.md)

De bestanden in `reference/` en de [oorspronkelijke overdracht](CODEX_PROMPT.md) zijn bewaard als historische informatie. Ze maken geen deel uit van de Android-app.
