enum Phase {
  idle('Uitgeschakeld'),
  connecting('Cast verbinden'),
  waiting('Wachten op YouTube'),
  mdx('MDX ophalen'),
  binding('Lounge koppelen'),
  monitoring('Verbonden'),
  available('Skip beschikbaar'),
  sending('Bezig met verzenden'),
  sent('Verzoek verzonden'),
  retrying('Opnieuw verbinden'),
  error('Verbindingsfout');

  const Phase(this.label);
  final String label;
  bool get busy => switch (this) {
    connecting || mdx || binding || sending => true,
    _ => false,
  };
}

enum Appearance { system, light, dark }

class Settings {
  const Settings({
    this.ip = '10.0.0.2',
    this.automatic = false,
    this.diagnosis = false,
    this.theme = Appearance.system,
  });
  final String ip;
  final bool automatic;
  final bool diagnosis;
  final Appearance theme;

  static bool validIp(String text) {
    final parts = text.split('.');
    if (parts.length != 4) return false;
    final bytes = <int>[];
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || '$n' != part || n < 0 || n > 255) return false;
      bytes.add(n);
    }
    // Only the chosen private LAN host may use a self-signed Cast certificate.
    return bytes[0] == 10 ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
        (bytes[0] == 192 && bytes[1] == 168);
  }

  factory Settings.from(Map data) {
    final ip = data['ip'];
    return Settings(
      ip: ip is String && validIp(ip) ? ip : const Settings().ip,
      automatic: data['automatic'] == true,
      diagnosis: data['diagnosis'] == true,
      theme:
          Appearance.values
              .where((item) => item.name == data['theme'])
              .firstOrNull ??
          Appearance.system,
    );
  }
  Map<String, Object> toMap() => {
    'ip': ip,
    'automatic': automatic,
    'diagnosis': diagnosis,
    'theme': theme.name,
  };
  Settings copyWith({
    String? ip,
    bool? automatic,
    bool? diagnosis,
    Appearance? theme,
  }) => Settings(
    ip: ip ?? this.ip,
    automatic: automatic ?? this.automatic,
    diagnosis: diagnosis ?? this.diagnosis,
    theme: theme ?? this.theme,
  );
}

class Snapshot {
  const Snapshot({
    this.phase = Phase.idle,
    this.detail = 'Start YouTube op je Chromecast en zet de monitor aan.',
    this.sent = 0,
    this.log = const [],
    this.offer,
  });
  final Phase phase;
  final String detail;
  final int sent;
  final List<String> log;
  final int? offer;
  bool get running => phase != Phase.idle && phase != Phase.error;
  Map<String, Object?> toMap() => {
    'phase': phase.name,
    'title': phase.label,
    'detail': detail,
    'sent': sent,
    'log': log,
    'offer': offer,
    'running': running,
  };
  factory Snapshot.from(Map data) => Snapshot(
    phase: Phase.values.byName(data['phase'] as String),
    detail: data['detail'] as String,
    sent: data['sent'] as int,
    log: List<String>.from(data['log'] as List),
    offer: data['offer'] as int?,
  );
}
