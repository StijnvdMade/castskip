# Protocol en diagnose

## Levensduur

De Flutter-interface bedient via `castskip/control` de niet-geëxporteerde Android-service. De service draait in hetzelfde proces, start alleen op verzoek vanuit de geopende app en heeft één aparte FlutterEngine met ingang `monitorMain`. Het kanaal `castskip/worker` bedient daarin één Dart-monitor. De service bewaart de laatste momentopname voor een opnieuw geopende Activity. Met `START_NOT_STICKY` is er geen herstart na procesverlies.

Private Android SharedPreferences bevatten het IPv4-adres, thema, modusschakelaars, wachttijd, maximumaantal pogingen, gekozen SponsorBlock-categorieën en updatevoorkeur. Ten hoogste vijf deadlines ten opzichte van het opstarten van Android bewaken de herlaadlimiet. Voor de updatecontrole worden het tijdstip en de laatst gevonden nieuwere versie bewaard. Er worden geen video-ID’s, afspeellijsten of segmentgegevens op schijf gezet. In het geheugen blijven maximaal 40 tijdgestempelde regels. De diagnose laat een kleine selectie booleans en getallen zien. Het netwerkpad levert nooit onbewerkte exceptions aan de UI. Stop sluit beide verbindingen en beëindigt de engine. Bij een ander adres worden eerst timers, aanvragen en de huidige sessie ongeldig. Een generatienummer voorkomt dat een laat antwoord de nieuwe staat wijzigt.

De permissies dienen voor netwerkverkeer, de zichtbare voorgrondservice met type connectedDevice, de notificatie en wake- en wifi-lock. CHANGE_WIFI_STATE voldoet aan de connectedDevice-voorwaarde. Er wordt geen wifi-netwerk geconfigureerd. De locks gelden alleen tijdens monitoring. Nieuwere Android-versies kunnen de wifi-lock beperken. Er is geen achtergrondstart bij boot, batterijvrijstelling, alarm of locatiescan.

## Ontvangers zoeken

Via **Chromecast zoeken** start Android NsdManager gedurende zes seconden een DNS-SD-zoekactie naar `_googlecast._tcp.`. De app verwerkt maximaal 64 diensten en vraagt de gegevens na elkaar op voor compatibiliteit met oudere Android-versies. Alleen privé-IPv4 en poort 8009 komen in aanmerking. Het TXT-veld `fn` kan een herkenbare naam geven. Dit is geen bewijs van identiteit. Alleen de gekozen ontvanger wordt opgeslagen. Annuleren en het sluiten van de Activity beëindigen de zoekactie. Controleer bij problemen of mDNS over wifi is toegestaan.

## Protocolpad

1. **Cast V2.** De TLS-verbinding gaat uitsluitend naar het gevalideerde privé-IP op poort 8009. Het certificaat van een Chromecast kan zelfondertekend zijn. De uitzondering geldt uitsluitend voor die socket. Dit geeft geen sterke apparaatidentificatie. Gebruik alleen een vertrouwd LAN. HTTPS naar YouTube blijft normaal gevalideerd en volgt geen redirects.
2. **Receiver.** De Dart-code leest de protobuf-envelop met big-endian lengte, inclusief gesplitste TLS-records. CONNECT en GET_STATUS gaan naar receiver-0. De monitor wacht op RECEIVER_STATUS en de bekende YouTube-app-ID 233637DE. Als namespaces worden gemeld, moet YouTube MDX erbij staan. Zonder actieve YouTube-app wacht de monitor. De heartbeat en statuscontrole lopen elke acht seconden. Er is geen LAUNCH of STOP.
3. **MDX.** CONNECT naar het actieve transport, gevolgd door getMdxSessionStatus op urn:x-cast:com.google.youtube.mdx. mdxSessionStatus levert data.screenId. De monitor controleert de ontvanger, de transport- en sessie-ID en vraagt periodiek de schermstatus opnieuw op. Verandering beëindigt de oude koppeling.
4. **Lounge.** De client stuurt de screenId naar YouTube voor een token en koppelt via bc/bind. De compatibiliteitsvelden komen uit casttube, met CastSkip als naam en een willekeurige client-ID per monitor. De events c en S leveren de sessieparameters. De parser accepteert JSON-arrays en decimale lengteframes. ACK begint per koppeling op −1 en volgt ook de al gelezen bind-events. Een long poll heeft RID rpc en een limiet van 45 seconden. Connect en de andere aanvragen hebben een limiet van 10 seconden.
5. **Aanbod.** Alleen een nieuw onAdStateChange met boolean true of de tekenreeks true, ongeacht hoofdletters, kan een aanbod geven. Het laatste relevante event in de batch beslist. Een ingetrokken of verlopen aanbod is onbruikbaar. Een lege poll geeft geen nieuw aanbod. De normale afspeelstatus en een expliciet ad-einde trekken het aanbod in.
6. **Opdracht.** Handmatige knop, meldingsactie en automatisering delen een eenmalig nummer met een geldigheid van vijf seconden. Het nummer wordt vóór netwerkverkeer geconsumeerd. Na een poging geldt een monotone afkoelperiode van vijf seconden en een aanhoudend positief signaal wordt onderdrukt tot een statusovergang. Zonder duidelijk einde kan daardoor een volgende advertentie worden gemist. De eerste opdracht gebruikt RID 1 en count=1, bijvoorbeeld req0__sc=skipAd. Alleen een geslaagde HTTP-aanvraag verhoogt beide opdrachttellers. Poll en opdracht mogen elkaar overlappen met dezelfde onveranderlijke sessie. Er is geen tweede gelijktijdige opdracht.
7. **Herstel.** Na 400/404, 408, 429, server- en tijdelijke verbindingsfouten volgt een nieuwe koppeling. Oude opdrachten worden niet herhaald. De wachttijd groeit van twee tot maximaal dertig seconden met willekeurige spreiding. Na vijf opeenvolgende fouten volgt een zichtbare minuut pauze voordat herstel hervat. TLS-fouten, ongeldige protocoldata en overige permanente fouten vereisen een nieuwe start.

## Optionele afspeelopdrachten

De monitor verwerkt per koppeling de hele batch voordat hij een opdracht kiest. Diagnose blokkeert ook de optionele statusopvragen en SponsorBlock. Bij ontbrekende of verouderde positiegegevens vraagt de monitor via getNowPlaying de status op. Het interval is vijf seconden bij de herlaadtruc, anders acht seconden bij zichtbare mediabediening of vijftien seconden voor SponsorBlock in de achtergrond. Na herladen volgt zo nodig gedurende maximaal vijftien seconden een controle om de drie seconden. Statusopvragen voor de mediabediening stoppen als de app naar de achtergrond gaat. Alle opdrachten delen dezelfde volgnummers. Statusopvragen verhogen de zichtbare tellers niet.

- **Positie.** nowPlaying, onVideoChange en onStateChange geven video, afspeelstatus en tijd door. De monitor schat een lopende positie met een monotone klok en de bekende snelheid. Een meting is maximaal 30 seconden bruikbaar. Reclame heeft een eigen tijdlijn. Bij een videowissel vervalt de oude positie. Een onbekende video, bekende livestream of expliciet geblokkeerde seek sluit de extra opdrachten uit.
- **Herlaadtruc.** adPlaying, een herkende actieve adState of afspeelstatus 1081 kan het blok markeren. Het tijdstip van de eerste detectie en de toenmalige videopositie blijven vast. Herhaalde actieve events stellen de timer niet uit. De wachttijd is tijdens het blok instelbaar. Een aangeboden gewone skip blokkeert herladen voor dat blok. De proefopdracht setPlaylist bevat de video-ID, positie in hele seconden en zo mogelijk listId en currentIndex. Het instelbare maximum van één tot vijf geldt per blok en in een schuivend venster van 60 seconden. Ook mislukte pogingen tellen voor deze limiet. De app bewaart het venster bij opnieuw koppelen en na het stoppen van de service. Elke volgende poging vereist minstens drie seconden tussenruimte en een positief reclamesignaal na de vorige poging. Een tussenbericht zonder skipgegevens start geen nieuwe poging. Een recente videopositie blijft bewaard tijdens bufferen en een gemelde startpositie van nul is geldig. Als dezelfde video aantoonbaar 2–15 seconden te vroeg hervat, mag CastSkip binnen vijftien seconden eenmaal seekTo naar de vastgelegde positie sturen. Een videowissel, pauze of handmatige bediening annuleert deze correctie. De ontvanger kan de wachtrij vervangen.
- **SponsorBlock.** De app vraagt via HTTPS `/api/skipSegments/{prefix}` op bij sponsor.ajay.app met vijf hexadecimale SHA-256-tekens en de gekozen categorieën. Het antwoord is begrensd tot 1 MiB en tien seconden. Een 404 betekent geen segmenten. Alleen een exacte video-ID, geselecteerde categorie, actie skip en geldige grenzen binnen de actuele duur komen in aanmerking. Een opgegeven positieve videoduur mag maximaal twee seconden afwijken. Bij een passend segment stuurt de monitor eenmaal seekTo met newTime en wacht dan op nieuwe positiegegevens. Pauze, reclame en oude antwoorden blokkeren de sprong. Een nieuw filmpje, andere categorieën of Stop annuleren het oude verzoek.

De interpretatie van deze ongedocumenteerde Lounge-events en opdrachten is met simulaties gecontroleerd. De uitwerking op de ontvanger is nog onbekend.

## Handmatige bediening en updates

De UI ontvangt een tijdelijk revisienummer voor de actuele video en sessie. De monitor verwerpt bediening voor oude revisies, ongeldige waarden en diagnosemodus. De Lounge-opdrachten play, pause, previous, next en seekTo volgen dezelfde volgnummers als skipAd. Bij actieve reclame zijn deze opdrachten geblokkeerd. Via het bestaande Cast-kanaal leest de app volume uit RECEIVER_STATUS. Alleen bij een regelbaar volume verstuurt hij op verzoek SET_VOLUME naar receiver-0 met level van 0 tot 1 of muted. De ontvanger bepaalt de weergegeven volumestand.

De UI leest maximaal 20 openbare releases van `https://api.github.com/repos/StijnvdMade/castskip/releases` via HTTPS zonder redirects of authenticatie. Alleen geüploade ARM64-APK’s met passende bestandsnaam en versietag komen in aanmerking. Het hoogste buildnummer wordt vergeleken met de geïnstalleerde Android-versie. De app opent alleen vaste profiel- en GitHub-adressen en gevalideerde releasetags. De Android-service haalt geen updates op en installeert niets.

## Probleemoplossing

| Waarneming | Controle |
|---|---|
| Cast verbinden blijft mislukken | Controleer privé-IP, wifi, isolatie, VPN en TCP 8009. |
| Wachten op YouTube | Controleer of YouTube daadwerkelijk op die ontvanger afspeelt. |
| MDX mislukt | Het actuele transport moet de MDX-namespace en een screenId leveren. Een andere receiver-app kan incompatibel zijn. |
| Lounge koppelen of TLS mislukt | Controleer internet, systeemtijd en HTTPS-filtering. Geen certificaatcontrole uitschakelen. De private API kan veranderd zijn. |
| Verbonden maar geen aanbod | Vergelijk in diagnosemodus het tijdstip en isSkipEnabled met de echte knop. Ontbrekende events zijn geen bewijs dat een advertentie niet overslaanbaar was. |
| Verzoek verzonden zonder tv-effect | Noteer tijd en zichtbare tv-status. HTTP 2xx bewijst alleen ontvangst op HTTP-niveau. Er is geen betrouwbare tv-bevestiging. |
| Herladen begint laat | Controleer de ingestelde wachttijd en het aantal pogingen. De ontvanger moet de positie van de hoofdvideo en een actieve reclame doorgeven. Een onvolledig of laat eerste signaal blijft mogelijk. |
| Geen volumeregelaar | Controleer of de ontvanger level en muted doorgeeft. Een vast volume kan niet worden aangepast. |
| Melding verdwijnt | Controleer Android-meldingen, achtergrondactiviteit en batterijbeleid. Na procesverlies is een nieuwe start nodig. |

## Vergelijkingsbronnen

- [PyChromecast YouTubeController](https://github.com/home-assistant-libs/pychromecast/blob/master/pychromecast/controllers/youtube.py) voor MDX-berichtnamen en screenId.
- [casttube YouTubeSession](https://github.com/ur1katz/casttube/blob/master/casttube/YouTubeSession.py) voor de bindvelden, tokenroute en opdrachttellers.
- [pyytlounge](https://pypi.org/project/pyytlounge/) en [iSponsorBlockTV](https://github.com/dmunozv04/iSponsorBlockTV) als referentie voor afspeelstatus en opdrachten.
- [SponsorBlock API](https://wiki.sponsor.ajay.app/w/API_Docs) voor hashprefix en segmentvelden.
- [Google Cast-overzicht](https://developers.google.com/cast/docs/overview) voor sender- en receiverrollen. Google documenteert deze Lounge-skiproute niet als stabiele Cast-interface.

De Dart-implementatie gebruikt geen Python-code of Python-dependencies. De vergelijking geeft geen garantie dat de huidige YouTube-ontvanger deze berichten nog ondersteunt.
