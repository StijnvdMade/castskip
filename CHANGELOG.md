# Wijzigingen

## 0.3.0+3

- Chromecast zoeken via Android NSD met apparaatnaam, privé-IP, handmatige terugval en keuze bij meerdere ontvangers. Geen nieuwe Android-permissies.
- Experimentele herlaadtruc met aanpasbare wachttijd vanaf reclamedetectie, recente videopositie, bekende afspeellijst en maximaal één poging per blok en per minuut.
- Optionele SponsorBlock-integratie met zeven categorieën, verkorte hash en lokale validatie van segmenten. Bron en licentie staan in de app en README.
- Afzonderlijke verzoekentellers. Diagnose blokkeert ook de nieuwe opdrachten en SponsorBlock-aanvragen. De twee nieuwe opties staan standaard uit, ook bij bestaande instellingen.
- 41 automatische tests. Netwerkdetectie, advertentiestatus, hervatpositie, wachtrij en het overslaan van segmenten moeten nog op een fysieke Chromecast worden gecontroleerd.

## 0.2.0+2

- Nieuwe Flutter-app voor Android met Nederlandse interface, automatische en handmatige bediening, diagnose, lokaal opgeslagen voorkeuren en licht, donker of systeemthema.
- Cast V2 en MDX sluiten aan op de actieve YouTube-app. De experimentele Lounge-client verwerkt statusupdates, houdt ACK en opdrachttellers apart en telt alleen HTTP 2xx als verzonden.
- Voorgrondservice met melding, tijdelijke locks, sessiebewaking en vertraagde herstelpogingen.
- Unit- en widgettests, Gradle-wrapper en automatische ARM64-builds met afzonderlijke testidentiteit en optionele persoonlijke ondertekening.
- De werkelijke advertentiedetectie, het effect van skipAd en langdurig achtergrondgebruik op OxygenOS blijven te testen.

## 0.1.0

Historisch, niet gevalideerd prototype onder `reference/legacy_flutter/`. Geen bevestigde productiebuild.
