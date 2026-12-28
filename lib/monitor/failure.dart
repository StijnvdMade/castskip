import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../cast/receiver.dart';
import '../lounge/client.dart';
import '../lounge/events.dart';

/// Deliberately never render an exception, URL, socket address or body.
String safeReason(Object error) => switch (error) {
  TlsException() => 'TLS mislukt. Controleer datum, netwerk en certificaten.',
  LoungeHttp(:final status) => 'YouTube Lounge gaf HTTP $status.',
  TimeoutException() => 'Geen antwoord binnen de tijd.',
  SocketException() ||
  HttpException() => 'Verbinding verbroken. Controleer wifi en het IP-adres.',
  FormatException() =>
    'Onverwacht antwoord. Mogelijk is het protocol gewijzigd.',
  MissingMdx() => 'Geen MDX of screenId. Controleer de YouTube-ontvanger.',
  SessionChanged() || LoungeEnded() => 'De afspeelsessie is gewijzigd.',
  _ => 'Onverwachte fout. Start de monitor opnieuw.',
};

bool recoverable(Object error) => switch (error) {
  LoungeHttp(:final status) =>
    [400, 404, 408, 429].contains(status) || status >= 500,
  SocketException() ||
  TimeoutException() ||
  HttpException() ||
  MissingMdx() ||
  SessionChanged() ||
  LoungeEnded() => true,
  _ => false,
};

Duration backoff(int failures, Random random) {
  final base = min(30, 1 << failures.clamp(1, 5));
  return Duration(milliseconds: min(30000, base * 1000 + random.nextInt(751)));
}
