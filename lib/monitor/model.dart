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

enum SegmentCategory {
  sponsor('Sponsoring'),
  selfpromo('Eigen promotie'),
  interaction('Like- en abonneerverzoeken'),
  intro('Intro'),
  outro('Outro'),
  preview('Vooruitblik'),
  musicOfftopic('Niet-muzikale delen');

  const SegmentCategory(this.label);
  final String label;
  String get key => this == musicOfftopic ? 'music_offtopic' : name;
}

class Settings {
  static const delays = [1, 2, 3, 4, 5, 7, 10, 15, 20, 30];
  const Settings({
    this.ip = '10.0.0.2',
    this.automatic = false,
    this.diagnosis = false,
    this.theme = Appearance.system,
    this.reload = false,
    this.delay = 1,
    this.sponsorBlock = false,
    this.categories = const {SegmentCategory.sponsor},
  });
  final String ip;
  final bool automatic;
  final bool diagnosis;
  final Appearance theme;
  final bool reload, sponsorBlock;
  final int delay;
  final Set<SegmentCategory> categories;
  bool get segmentsEnabled =>
      !diagnosis && sponsorBlock && categories.isNotEmpty;
  bool get needsPlayback => !diagnosis && (reload || segmentsEnabled);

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
    final keys = data['categories'];
    final delay = data['delay'];
    return Settings(
      ip: ip is String && validIp(ip) ? ip : const Settings().ip,
      automatic: data['automatic'] == true,
      diagnosis: data['diagnosis'] == true,
      reload: data['reload'] == true,
      delay: delay is int && delays.contains(delay) ? delay : 1,
      sponsorBlock: data['sponsorBlock'] == true,
      categories: keys is List
          ? Set.unmodifiable(
              SegmentCategory.values.where((c) => keys.contains(c.key)),
            )
          : const {SegmentCategory.sponsor},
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
    'reload': reload,
    'delay': delay,
    'sponsorBlock': sponsorBlock,
    'categories': categories.map((c) => c.key).toList(),
  };
  Settings copyWith({
    String? ip,
    bool? automatic,
    bool? diagnosis,
    Appearance? theme,
    bool? reload,
    int? delay,
    bool? sponsorBlock,
    Set<SegmentCategory>? categories,
  }) => Settings(
    ip: ip ?? this.ip,
    automatic: automatic ?? this.automatic,
    diagnosis: diagnosis ?? this.diagnosis,
    theme: theme ?? this.theme,
    reload: reload ?? this.reload,
    delay: delay ?? this.delay,
    sponsorBlock: sponsorBlock ?? this.sponsorBlock,
    categories: categories ?? this.categories,
  );
}

class Snapshot {
  const Snapshot({
    this.phase = Phase.idle,
    this.detail = 'Start YouTube op je Chromecast en zet de monitor aan.',
    this.sent = 0,
    this.reloads = 0,
    this.seeks = 0,
    this.log = const [],
    this.offer,
  });
  final Phase phase;
  final String detail;
  final int sent, reloads, seeks;
  final List<String> log;
  final int? offer;
  bool get running => phase != Phase.idle && phase != Phase.error;
  Map<String, Object?> toMap() => {
    'phase': phase.name,
    'title': phase.label,
    'detail': detail,
    'sent': sent,
    'reloads': reloads,
    'seeks': seeks,
    'log': log,
    'offer': offer,
    'running': running,
  };
  factory Snapshot.from(Map data) => Snapshot(
    phase: Phase.values.byName(data['phase'] as String),
    detail: data['detail'] as String,
    sent: data['sent'] as int,
    reloads: data['reloads'] as int? ?? 0,
    seeks: data['seeks'] as int? ?? 0,
    log: List<String>.from(data['log'] as List),
    offer: data['offer'] as int?,
  );
}
