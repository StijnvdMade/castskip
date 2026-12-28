# Werken aan CastSkip

- Lees eerst CODEX_PROMPT.md en de huidige protocol- en testnotities. Behoud reference/ en de overdracht ongewijzigd. Voer de historische code niet uit en formatteer uitsluitend lib en test.
- Houd de Nederlandse UI gescheiden van de Android-service. De Dart-monitor in de service is de enige eigenaar van sockets, timers, sessies en skipstatus. Nieuwe platformen krijgen een eigen adapter.
- Sluit alleen aan op bestaande YouTube-sessies. Geen LAUNCH, STOP, play/pause of automatisch aanvullen van de wachtrij. Stuur skipAd alleen op een actueel expliciet aanbod via dezelfde SkipGate. Diagnose moet alle opdrachten blokkeren. HTTP 2xx is geen tv-bevestiging.
- Alleen de expliciet ingeschakelde herlaadtruc mag setPlaylist gebruiken, met dezelfde video, recente positie, bekende lijst en maximaal één poging per reclameblok en per minuut. Geef een expliciet skipaanbod voorrang.
- Alleen na inschakelen van SponsorBlock en keuze van categorieën mag de app de hashprefix opvragen en seekTo gebruiken voor geldige segmenten van de actuele video. Houd videogegevens en segmenten in het geheugen. Blokkeer deze aanvragen ook tijdens diagnose.
- Start Android NSD alleen op verzoek. Behoud selectie door de gebruiker en handmatige invoer van privé-IPv4.
- Stop en IP-wijziging moeten alle oude callbacks ongeldig maken. Test zowel de succesvolle als de late, dubbele en foutieve antwoorden. Gebruik fakes in CI. Verbind nooit vanuit CI met een echte Chromecast.
- Bewaar geen credentials of response bodies. Gebruik veilige foutcategorieën en korte, geredigeerde logs. Vraag alleen benodigde permissies. Geen nieuwe externe dienst of betaalde dependency zonder overleg.
- Behoud nl.steen.castskip voor persoonlijke releases en nl.steen.castskip.test voor tests. Beveilig de persoonlijke sleutel met GitHub Secrets. Verander de buildnummerteller niet zonder migratie. Commit pubspec.lock en de Gradle-wrapper.
- Gebruik de Flutter-versie uit .github/workflows/android.yml. Voer flutter pub get --enforce-lockfile, dart format lib test, flutter analyze en flutter test uit. Controleer een ARM64-APK, certificaat en manifest bij Android-wijzigingen.
- Werk README, CHANGELOG en docs/TESTPLAN.md bij. Rapporteer versie, uitgevoerde controles, APK-locatie en alle ongeteste hardwarepunten. Houd experimentele uitbreidingen uit de standaardroute. Maak duidelijke, gerichte commits.
