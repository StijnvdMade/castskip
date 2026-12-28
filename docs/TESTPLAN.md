# Teststatus en acceptatie

## Stand van 0.2.0

| Onderdeel | Geïmplementeerd | Mocktest | Android-build | Hardware | Experimenteel |
|---|---|---|---|---|---|
| Cast V2, heartbeat, ontvanger, MDX | Ja | Ja, plus lokale TLS-simulator | Ja | Open | Ja |
| Lounge, frames, ACK, commando's | Ja | Ja | Ja | Open | Ja |
| Handmatig, automatisch, diagnose, cooldown | Ja | Ja | Ja | Open | Ja |
| Stop, IP-wijziging en opnieuw koppelen | Ja | Ja | Ja | Open | Ja |
| Thema, IP, logboek en servicebediening | Ja | Flutter-widgets en nagebootst platformkanaal | Ja | Open | Nee |
| Service, locks en meldingsacties | Ja | Alleen de Flutter-kant | Ja | Open | Ja |
| Vaste releasehandtekening | Configureerbaar | Lokale tijdelijke testsleutel | Ja | Update open | Sleutel vereist |
| Bevestigde tv-skip | Geen betrouwbare bron bekend | Geen | Geen | Open | Ja |

Lokale controles omvatten opmaak, Flutter-analyse, 24 automatische tests, ARM64-compilatie en controle van de pakketmetadata en de handtekening. Een lokale test met een zelfondertekende TLS-nepontvanger bereikte de verwachte test-screenId. De tests in CI gebruiken geen echt LAN-apparaat, geen echte advertentiedata en geen YouTube-login. Een build is geen installatietest.

## Praktijkproef met OnePlus 11 en Chromecast v3

Noteer per proef de build, OxygenOS-versie, ontvangerfirmware, tijd, waargenomen tv-knop, appstatus, aantal verzonden verzoeken en het tv-resultaat. Gebruik geen tokens of video-ID's in een rapport.

1. Installeer op de CPH2449. Weiger meldingen, controleer de uitleg en geef daarna toestemming. Probeer een fout adres en corrigeer dit. Controleer behoud van IP, thema en diagnose na heropening en procesherstart. De monitor mag na procesverlies niet zelf starten.
2. Start diagnose zonder actieve YouTube-sessie. De monitor hoort te wachten. Start casting vanaf een andere telefoon. Controleer dat de huidige wachtrij en afspeelpositie intact blijven en dat de oorspronkelijke telefoon de bediening behoudt.
3. Vergelijk bij een gewone korte video, een niet-overslaanbare advertentie en een overslaanbare advertentie de logtijden met de tv. Diagnose mag nooit een verzoek versturen. Noteer of isSkipEnabled daadwerkelijk verschijnt en wanneer het verdwijnt.
4. Schakel diagnose uit. Test de handmatige knop en los daarvan de actie in de melding bij een volgende aanbieding. Tik ook snel twee keer. Verwacht maximaal één verzoek per aanbod. Controleer de tv onafhankelijk van de HTTP-teller. Herhaal met automatisch overslaan en met twee opeenvolgende advertenties.
5. Minimaliseer de app, wissel tussen apps en vergrendel het scherm minstens 15 minuten. Controleer de melding en ontvangst van nieuwe events, ook als de oorspronkelijke telefoon loskoppelt terwijl YouTube doorspeelt. Open de UI opnieuw. Er hoort één monitor met dezelfde teller te zijn.
6. Verbreek wifi tijdelijk en herstel de verbinding. Controleer wachttijd en herstel. Wissel van ontvangersessie, beëindig YouTube en start het opnieuw. Een oud aanbod mag niet uitvoerbaar blijven. Herhaal tijdens het wijzigen van het IP en bij Stop tijdens een lange poll.
7. Stop vanuit de melding, controleer of de melding verdwijnt en de UI synchroniseert. Controleer zo nodig met `adb shell dumpsys activity services` en `adb shell dumpsys power` of de service en de CastSkip-lock weg zijn. Test geforceerd stoppen apart.
8. Installeer twee opeenvolgende **release**-builds met dezelfde persoonlijke sleutel via `adb install -r` of de normale pakketinstaller. Controleer dat het IP en de voorkeuren behouden blijven.

## Uitgesteld tot na acceptatie

Er zijn geen verborgen proefcommando's of lege knoppen. Voor een volgende versie zijn dit de voorwaarden voordat een optionele functie wordt aangezet.

- SponsorBlock vereist expliciete toestemming per categorie, actuele video-identiteit en tests met verouderde segmenten, geldige grenzen en seek-ondersteuning.
- Autoplay vereist aantoonbaar lege wachtrij, ondersteunde bediening en toestemming. Test dat bestaande afspeellijsten ongemoeid blijven.
- mDNS en Android TV vereisen aparte permissie- en compatibiliteitstests. Behoud de handmatige IP-route.
- iOS heeft een platformadapter nodig met een afzonderlijk onderzoek naar achtergrondtijd en distributie. Een fysieke knop vereist geauthenticeerde lokale bediening en dezelfde aanbodcontrole.
