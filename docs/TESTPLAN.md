# Teststatus en acceptatie

## Stand van 0.6.1

| Onderdeel | Geïmplementeerd | Mocktest | Android-build | Hardware | Experimenteel |
|---|---|---|---|---|---|
| Cast V2, heartbeat, ontvanger, MDX | Ja | Ja, plus lokale TLS-simulator | Ja | Open | Ja |
| Lounge, frames, ACK, commando's | Ja | Ja | Ja | Open | Ja |
| Handmatig, automatisch, diagnose, cooldown | Ja | Ja | Ja | Open | Ja |
| Stop, IP-wijziging en opnieuw koppelen | Ja | Ja | Ja | Open | Ja |
| Thema, IP, logboek en servicebediening | Ja | Flutter-widgets en nagebootst platformkanaal | Ja | Open | Nee |
| Service, locks en meldingsacties | Ja | Hersteloptie, tijdelijke fouten, netwerkherstel en Stop in Flutter | Ja | Android-callbacks en procesherstel open | Ja |
| Chromecast zoeken en kiezen | Ja | Gesimuleerd platformkanaal, selectie, duplicaten, geen resultaten | Ja | NSD open | Ja |
| Herlaadtruc | Ja | Timer, positie, lijst, wijzigingen, limieten en skipvoorrang | Ja | Open | Ja |
| SponsorBlock | Ja | Hashprefix, categorieën, grenzen, seek, fouten en annuleren | Ja | API en tv open | Ja |
| Handmatige mediabediening en volume | Ja | Widget, sessiewissel, Lounge en Cast-berichten | Ja | Open | Ja |
| GitHub-updates en profiel | Ja | Releasefilter, versie, offline, melding en links | Ja | Android-browser open | Nee |
| Herstel na herstart op 0:00 | Ja | Herhaalde nul, bufferen, oude tijd, aparte ID en tijd, pauze, videowissel en skip na herladen | Ja | Open | Ja |
| Titel bij afspelen | Ja | Directe en late titel, lange titel | Ja | oEmbed en ontvanger open | Ja |
| Optionele Autoplay | Ja | Wachtrij, herhaalde statussen, aanbevelingen, openbare pagina en annulering | Ja | YouTube en tv open | Ja |
| Alleen SponsorBlock | Ja | Modi, geblokkeerde acties, categorieën en tabletweergave | Ja | Tablet open | Nee |
| Vaste releasehandtekening | Configureerbaar | Lokale tijdelijke testsleutel | Ja | Update open | Sleutel vereist |
| Bevestigde tv-skip | Geen betrouwbare bron bekend | Geen | Geen | Open | Ja |

Lokale controles omvatten opmaak, Flutter-analyse, 138 automatische tests, ARM64-compilatie en controle van de pakketmetadata en de handtekening. Een lokale test met een zelfondertekende TLS-nepontvanger bereikte de verwachte test-screenId. De tests in CI gebruiken geen echt LAN-apparaat, geen echte advertentiedata en geen YouTube-login. Een build is geen installatietest.

## Praktijkproef met OnePlus 11 en Chromecast v3

Noteer per proef de build, OxygenOS-versie, ontvangerfirmware, tijd, waargenomen tv-knop, appstatus, aantal verzonden verzoeken en het tv-resultaat. Gebruik geen tokens of video-ID's in een rapport.

1. Installeer op de CPH2449. Weiger meldingen, controleer de uitleg en geef daarna toestemming. Probeer een fout adres en corrigeer dit. Controleer behoud van IP, thema en diagnose na heropening en procesherstart. Met Monitor herstellen uit mag de monitor na procesverlies niet zelf starten.
2. Start diagnose zonder actieve YouTube-sessie. De monitor hoort te wachten. Start casting vanaf een andere telefoon. Controleer dat de huidige wachtrij en afspeelpositie intact blijven en dat de oorspronkelijke telefoon de bediening behoudt.
3. Vergelijk bij een gewone korte video, een niet-overslaanbare advertentie en een overslaanbare advertentie de logtijden met de tv. Diagnose mag nooit een verzoek versturen. Noteer of isSkipEnabled daadwerkelijk verschijnt en wanneer het verdwijnt.
4. Schakel diagnose uit. Test de handmatige knop en los daarvan de actie in de melding bij een volgende aanbieding. Tik ook snel twee keer. Verwacht maximaal één verzoek per aanbod. Controleer de tv onafhankelijk van de HTTP-teller. Herhaal met automatisch overslaan en met twee opeenvolgende advertenties.
5. Minimaliseer de app, wissel tussen apps en vergrendel het scherm minstens 15 minuten. Controleer de melding en ontvangst van nieuwe events, ook als de oorspronkelijke telefoon loskoppelt terwijl YouTube doorspeelt. Open de UI opnieuw. Er hoort één monitor met dezelfde teller te zijn.
6. Verbreek wifi tijdelijk en herstel de verbinding. Controleer wachttijd en herstel. Wissel van ontvangersessie, beëindig YouTube en start het opnieuw. Een oud aanbod mag niet uitvoerbaar blijven. Herhaal tijdens het wijzigen van het IP en bij Stop tijdens een lange poll.
7. Stop vanuit de melding, controleer of de melding verdwijnt en de UI synchroniseert. Controleer zo nodig met `adb shell dumpsys activity services` en `adb shell dumpsys power` of de service en de CastSkip-lock weg zijn. Test geforceerd stoppen apart.
8. Installeer twee opeenvolgende **release**-builds met dezelfde persoonlijke sleutel via `adb install -r` of de normale pakketinstaller. Controleer dat het IP en de voorkeuren behouden blijven.

## Aanvullende praktijktests vanaf 0.3.0

- **Zoeken.** Kies op hetzelfde wifi-netwerk **Chromecast zoeken** en vergelijk naam en adres met de router. Probeer meerdere apparaten, afbreken, opnieuw zoeken, een gastnetwerk en handmatig invoeren. Bij een ander gekozen IP hoort de monitor opnieuw te koppelen.
- **Herlaadtruc.** Gebruik een vervangbare afspeellijst. Begin met 1 seconde, herhaal met 10 seconden en verkort tijdens een blok. Vergelijk de positie vóór reclame en na herladen, de wachtrij en het aantal pogingen. Test zonder skipgegevens, met een gewone skip, vóór de eerste videopositie, bij twee reclameblokken binnen één minuut en na een korte verbindingsonderbreking. Noteer of opnieuw reclame verschijnt.
- **SponsorBlock.** Gebruik een video met bekende sponsor- en introsegmenten. Controleer eerst alleen Sponsoring, daarna ook Intro. Vergelijk de werkelijke sprong met de eindtijd. Pauzeer, spoel terug en wissel van video terwijl de gegevens worden opgehaald. Test zonder categorie en zonder bereik van sponsor.ajay.app. Controleer dat gewone skips blijven werken.
- **Samenloop.** Zet beide opties aan. Test diagnose, handmatige en automatische skip, uitzetten tijdens de wachttijd, een gesloten scherm en Stop. Controleer per soort of de teller alleen geslaagde HTTP-verzoeken bevat. Controleer na opnieuw openen of de instellingen behouden blijven.

## Praktijkproef voor 0.4.0

Vanaf 0.6.0 geldt de ingestelde limiet per minuut over verschillende reclameblokken. Per blok is er hoogstens één poging.

- Test met twee advertenties van 15 seconden. Vergelijk bij limiet 1 en 3 het begin van de eerste advertentie, tijdstip van de eerste poging, aantal pogingen, het oorspronkelijke tijdstip van de video en de werkelijk hervatte positie. Controleer het logboek op een enkele correctie bij 5–10 seconden achterstand. Controleer ook een eerste reclame zonder bekende positie en een herlaadpoging gevolgd door een gewone skip.
- Speel een video af, pauzeer, sleep de tijdlijn en gebruik de knoppen voor tien seconden terug of vooruit, vorige en volgende. Test een wachtrij van één en meerdere video's en controleer bediening na een videowissel.
- Test bij laag volume de schuif, dempen en het herstellen van het geluid. Controleer of de app reageert als een andere telefoon het volume verandert. Herhaal met actieve reclame en diagnose.
- Open LinkedIn, de repository en de releases onder Instellingen. Controleer handmatig online en offline. Vergelijk na een volgende publicatie de banner met de echte buildnummers. Uitzetten van de automatische controle mag handmatig controleren niet blokkeren.

## Praktijkproef voor 0.5.0

- **Hervatpositie.** Gebruik een langere video en noteer de tijd voordat een reclame verschijnt. Vergelijk bij een terugval naar het begin de logregel Hervatcorrectie met het werkelijke resultaat. Herhaal met twee advertenties, een tijdelijke laadstatus en een pauze of handmatige sprong. Test ook met SponsorBlock en een intro vanaf 0:00. De intro mag het herstel niet onderbreken. Een andere video mag geen oude positie overnemen.
- **Titel.** Controleer bij twee opeenvolgende video's, ook met lange titels, of de titel overeenkomt. Herhaal bij een ontbrekende titel, tijdens reclame en na wisselen van app. In de Cloud-omgeving gaf de netwerkproxy HTTP 403 bij een live oEmbed-test. De ontvangst via YouTube is nog onbevestigd.
- **Autoplay.** Controleer met en zonder eigen volgende video. Voeg ook handmatig een video toe voordat de aanbeveling wordt verwerkt. Controleer de volgorde op de tv. Zet Autoplay uit, ook wanneer er al een aanbeveling staat. Zonder gegevens over wachtrij of aanbeveling mag niets worden toegevoegd.
- **Alleen SponsorBlock.** Zet alle gewone automatisering aan en kies daarna deze modus. Controleer of de tablet alleen de ontvanger, monitor en segmentkeuze toont en de melding uitsluitend Stop biedt. Test een bekend segment, een film zonder segmenten en een wisseling van categorie. Vergrendel de tablet, open Home Assistant en controleer later de verbinding. Controleer na opnieuw openen en terugschakelen het behoud van voorkeuren.

## Praktijkproef voor 0.5.1

De bewaarde broncode onder `reference/legacy_flutter` vermeldt 0.1.0 en bevat alleen de gewone skipopdracht. Het gedrag van andere installaties met dat versienummer kan ervan afwijken. De eerste controleerbare herlaadopdracht in deze Git-geschiedenis staat in 0.3.0. Een test met nagebootst HTTP-verkeer vergelijkt de verzonden velden, inclusief positie, lijst en index.

1. Laat een langere video ten minste een minuut spelen. Kies eerst één poging en één seconde wachttijd. Noteer de tijd bij de reclame en vergelijk die met het doel in de logregel **Herladen**. De duur van de reclame mag niet meetellen.
2. Bij een terugval naar het begin hoort een gemelde 0:00 op zichzelf geen correctie te verbruiken. Controleer zodra de video echt speelt de eventuele logregel **Hervatcorrectie** en de uiteindelijke tijd op de tv. Bij een onbetrouwbare positie vóór reclame hoort **Geen herlading** in het logboek.
3. Herhaal met een minuutlimiet van drie, een dubbele reclame en een later beschikbaar skipsignaal. Controleer doel, tijd tussen pogingen en hervatpositie. Test ook een pauze, een andere video en een eerste reclame vóór aanvang.
4. Houd tijdens de vergelijking maar één monitor actief. Noteer bij afwijkingen alleen de versie, tijden en relevante logregels. Deel geen video-ID's of sessiegegevens.

## Praktijkproef voor 0.6.0

De simulaties in `test/monitor/resume_test.dart` omvatten onder meer een meting van 405 seconden, drie seconden verder afspelen en een terugval naar 0,8 seconde bij de overgang naar reclame. Na twaalf seconden reclame blijft het doel 408 seconden. In een tweede proef op 405 seconden onderbreekt een actieve reclame de meetreeks van 0,8 en 2,8 seconden. Bij een volgend actief signaal blijft het doel 405 seconden. Bij een expliciet reclame-einde of een verlopen klok volstaat de losse 2,8 ook niet als nieuw doel. Controleer daarnaast de volgende situaties op de tv met één actieve monitor en een vervangbare wachtrij.

1. Zet automatisch herladen uit. Vergelijk **Skipknop gebruiken** bij een echte skipknop en **Video herladen** bij een andere reclame. Controleer de melding wanneer de positie ontbreekt. Kijk of de lijst en index op de tv behouden blijven.
2. Schakel de herlaadtruc in, begin met twee seconden en probeer ook 1 en 30. Vergelijk bij een onderbreking midden in een langere video de tijd vlak voor de reclame met **Herladen · doel**. Test ook na bufferen, tijdens een gepauzeerde reclame en bij twee advertenties achter elkaar. Controleer maximaal één poging per blok en de voorrang van een gewone skip.
3. Bij een terugval naar het begin of vijf tot tien seconden achterstand hoort hoogstens één **Hervatcorrectie** te volgen nadat de hoofdvideo weer aantoonbaar speelt. Controleer de uiteindelijke tijd op de tv. Herhaal met handmatig zoeken naar nul, een andere video en een gewijzigde wachtrij. Geen oude correctie mag alsnog worden uitgevoerd.
4. Controleer bij onbekende wachtrij **Geen herlading** in het logboek en probeer de handmatige actie. Verbreek wifi tijdens herladen en controleer dat een onzekere opdracht na herstel niet blind wordt herhaald.
5. Herhaal met het scherm vergrendeld. Let op de achtergrondverbinding, batterij en dataverbruik bij de frequentere statusvragen. Controleer afzonderlijk dat **Alleen SponsorBlock** en diagnose geen herlaad- of correctieopdracht versturen.

## Praktijkproef voor 0.6.1

In de simulaties kon versie 0.6.0 de toevoeging blijven uitstellen bij herhaalde statusmeldingen, vroege aanbevelingen verliezen en een SponsorBlock-sprong tot aan het video-einde uitvoeren. De tests in `test/monitor/autoplay_test.dart` dekken deze volgordes af. De livecontrole van een openbare YouTube-pagina liep in de Cloud tegen HTTP 403 van de netwerkproxy aan. De structuur en foutafhandeling zijn getest met nagebootste pagina’s.

1. Gebruik één CastSkip-monitor. Zet Autoplay aan en SponsorBlock uit. Start een losse video zonder eigen vervolgvideo. Controleer al tijdens het afspelen de Autoplay-regels in het logboek en de zichtbare wachtrij. Noteer of de volgende video werkelijk begint. Een HTTP-antwoord bewijst dat niet.
2. Herhaal met een zelf gekozen volgende video en voeg ook tijdens de wachttijd handmatig iets toe. Controleer volgorde en aantal. Test ook na een herlading, tijdens reclame en bij een wisseling van video of verbinding.
3. Probeer dezelfde video met SponsorBlock aan, eerst met alleen Sponsoring en daarna met Outro. Bij een segment dat doorloopt tot in de laatste drie seconden mag geen automatische sprong plaatsvinden. Controleer de eindtijd op de tv en zoek in het logboek naar **laatste videometing**. Een meting die enkele seconden eerder binnenkwam is geen bewijs van een onderbreking.
4. Herhaal met het scherm vergrendeld. Controleer daarna dat uitgeschakelde Autoplay, diagnose en Alleen SponsorBlock geen aanbeveling ophalen of toevoegen. Deel bij afwijkingen alleen de versie, tijden en relevante logregels.
5. Zet op de OnePlus 11 de achtergrondactiviteit aan en start de monitor. Test vijftien minuten met een andere app op de voorgrond en vijftien minuten met het scherm uit. Gebruik bekende SponsorBlock-segmenten en vergelijk een herlaadpoging met de tv. Controleer bij terugkomst het logboek vóór het afsluiten. Noteer vooral de regel vóór een nieuwe reeks Cast verbinden, MDX ophalen en Lounge koppelen.
6. Verbreek wifi en herstel de verbinding. Controleer één hersteltraject, geen dubbele opdrachten en de voortgang van SponsorBlock. Controleer dat een kort gemist antwoord in dezelfde sessie kan herstellen. Test ook Stop tijdens het wachten en een werkelijke wijziging van de Cast-sessie.
7. Test met Monitor herstellen uit en aan, steeds na opnieuw starten van de monitor. Controleer na door Android veroorzaakt procesverlies of de service met toestemming herstelt. Geforceerd stoppen is een afzonderlijk geval en moet de service beëindigen. Controleer ook Stop vanuit de melding en een herstart van het toestel.

## Uitgesteld tot na acceptatie

Er zijn geen verborgen proefcommando's of lege knoppen. Voor een volgende versie zijn dit de voorwaarden voordat een optionele functie wordt aangezet.

- Android TV vereist aparte compatibiliteitstests. Behoud de handmatige IP-route.
- iOS heeft een platformadapter nodig met een afzonderlijk onderzoek naar achtergrondtijd en distributie. Een fysieke knop vereist geauthenticeerde lokale bediening en dezelfde aanbodcontrole.
