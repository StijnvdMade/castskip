# Wijzigingen

## 0.6.0+7

- Aparte knoppen voor de gewone skip en handmatig herladen, ook als automatisch herladen uitstaat. De wachtrijwaarschuwing en redenen voor een geblokkeerde actie staan bij de bediening of in het logboek.
- Automatisch herladen na 1–30 seconden, standaard 2 bij een nieuwe installatie. Maximaal één poging per reclameblok. Het opgeslagen maximum geldt nu per schuivende minuut. Automatische vervanging vereist een bekende lijst of recente bevestiging dat er geen volgende video is.
- De monitor vraagt in de gewone modus ongeveer elke twee seconden de status op. De videoklok behoudt een betrouwbare positie bij gecachete meldingen, buffering en een verdachte terugval. Eén hervatcorrectie vereist twee afzonderlijke, consistente metingen.
- Lounge-opdrachten gebruiken één wachtrij, vaste req0-velden en vooraf gereserveerde RID en ofs. Een time-out veroorzaakt geen automatische herhaling van de onzekere opdracht.
- Gesimuleerde ontvangers en formuliercontroles geven nog geen zekerheid over de werking op een fysieke Chromecast.

## 0.5.1+6

- De herlaadtruc weigert onbetrouwbare startposities, ook na meerdere nulmetingen, kort bufferen en een klok die lokaal verder telt. Een expliciet klaargezette video kan nog steeds een eerste reclame op 0:00 krijgen.
- Na herladen wacht de eenmalige hervatcorrectie op een positieve tijdmelding van dezelfde spelende video. Een latere gewone skip krijgt voorrang en behoudt de positie van een al verzonden herlading.
- Het logboek vermeldt de doelpositie in seconden, een eventuele correctie en het ontbreken van een betrouwbare positie. De werking op een fysieke Chromecast is nog te controleren.

## 0.5.0+5

- Het herstel na herladen herkent ook een volledige herstart van dezelfde video. De oorspronkelijke positie blijft beschikbaar bij tijdelijke lege statussen en opeenvolgende pogingen. Eén verdachte nulmeting vlak vóór een reclame mag geen herlading vanaf het begin veroorzaken. Een intro op 0:00 kan de hervatcorrectie niet meer verdringen.
- Videotitel bij de mediabediening, met voorkeur voor de bestaande sessie. Een ontbrekende openbare titel kan via YouTube oEmbed worden opgehaald.
- Optionele Autoplay voegt bij een bevestigde lege wachtrij na de huidige video één actuele YouTube-aanbeveling toe. De bestaande wachtrij houdt voorrang.
- Nieuwe modus Alleen SponsorBlock met vereenvoudigde tabletweergave en directe categoriekeuze. Advertentie- en mediaopdrachten blijven in deze modus geblokkeerd.
- De werkelijke hervatting, titelbeschikbaarheid, aanbevelingen en werking op een Android-tablet zijn nog te controleren op hardware.

## 0.4.0+4

- Mediabediening op het hoofdscherm met een tijdlijn, tien seconden terug of vooruit, vorige en volgende video en afspelen of pauzeren. Volume en dempen lopen via Cast V2.
- Herlaadlimiet instelbaar van één tot vijf per blok en per schuivende minuut. Herhalingen vereisen een nieuw actief signaal en minstens drie seconden tussenruimte.
- De monitor bewaart een recente positie tijdens bufferen, herkent een gemelde startpositie van nul en past de wachttijd ook bij onvolledige skipgegevens toe. Bij gemeten achterstand op dezelfde hervatte video volgt hoogstens één positiecorrectie.
- In-app melding bij een nieuwere openbare GitHub-build met ARM64-APK. Automatische controle bij openen of hervatten is uitschakelbaar. Handmatige controle en links naar de repository, releases en het LinkedIn-profiel van Stijn van der Made staan onder Instellingen.
- Getest met gesimuleerde ontvangers. De eerste advertentie, hervatpositie, bedieningsopdrachten en Android-links moeten op het toestel worden gecontroleerd. Een vaste resolutie via Lounge is niet aangetoond.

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
