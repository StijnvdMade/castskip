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
  static const maxAttempts = 5;
  static const defaultDelay = 2;
  static final delays = List<int>.generate(30, (i) => i + 1, growable: false);
  const Settings({
    this.ip = '10.0.0.2',
    this.automatic = false,
    this.restoreMonitor = false,
    this.diagnosis = false,
    this.theme = Appearance.system,
    this.reload = false,
    this.delay = defaultDelay,
    this.attempts = 1,
    this.sponsorBlock = false,
    this.sponsorOnly = false,
    this.autoplay = false,
    this.categories = const {SegmentCategory.sponsor},
  });
  final String ip;
  final bool automatic, restoreMonitor;
  final bool diagnosis;
  final Appearance theme;
  final bool reload, sponsorBlock, sponsorOnly, autoplay;
  final int delay, attempts;
  final Set<SegmentCategory> categories;
  bool get fullControls => !diagnosis && !sponsorOnly;
  bool get reloadEnabled => fullControls && reload;
  bool get autoplayEnabled => fullControls && autoplay;
  bool get segmentsEnabled =>
      !diagnosis && (sponsorOnly || sponsorBlock) && categories.isNotEmpty;
  bool get needsPlayback => reloadEnabled || autoplayEnabled || segmentsEnabled;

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
    final attempts = data['attempts'];
    return Settings(
      ip: ip is String && validIp(ip) ? ip : const Settings().ip,
      automatic: data['automatic'] == true,
      restoreMonitor: data['restoreMonitor'] == true,
      diagnosis: data['diagnosis'] == true,
      reload: data['reload'] == true,
      attempts: attempts is int && attempts >= 1 && attempts <= maxAttempts
          ? attempts
          : 1,
      delay: delay is int && delays.contains(delay) ? delay : defaultDelay,
      sponsorBlock: data['sponsorBlock'] == true,
      sponsorOnly: data['sponsorOnly'] == true && data['diagnosis'] != true,
      autoplay: data['autoplay'] == true,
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
    'restoreMonitor': restoreMonitor,
    'diagnosis': diagnosis,
    'theme': theme.name,
    'reload': reload,
    'delay': delay,
    'attempts': attempts,
    'sponsorBlock': sponsorBlock,
    'sponsorOnly': sponsorOnly,
    'autoplay': autoplay,
    'categories': categories.map((c) => c.key).toList(),
  };
  Settings copyWith({
    String? ip,
    bool? automatic,
    bool? restoreMonitor,
    bool? diagnosis,
    Appearance? theme,
    bool? reload,
    int? delay,
    int? attempts,
    bool? sponsorBlock,
    bool? sponsorOnly,
    bool? autoplay,
    Set<SegmentCategory>? categories,
  }) => Settings(
    ip: ip ?? this.ip,
    automatic: automatic ?? this.automatic,
    restoreMonitor: restoreMonitor ?? this.restoreMonitor,
    diagnosis: diagnosis ?? this.diagnosis,
    theme: theme ?? this.theme,
    reload: reload ?? this.reload,
    delay: delay ?? this.delay,
    attempts: attempts ?? this.attempts,
    sponsorBlock: sponsorBlock ?? this.sponsorBlock,
    sponsorOnly: sponsorOnly ?? this.sponsorOnly,
    autoplay: autoplay ?? this.autoplay,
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
    this.media,
  });
  final Phase phase;
  final String detail;
  final int sent, reloads, seeks;
  final List<String> log;
  final int? offer;
  final MediaStatus? media;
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
    'media': media?.toMap(),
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
    media: data['media'] is Map ? MediaStatus.from(data['media'] as Map) : null,
  );
}

enum MediaKey { previous, play, pause, next, seek, reload, volume, mute }

typedef CastVolume = ({double level, bool muted});

/// Only a temporary session/video number crosses the UI bridge, never an ID.
class MediaStatus {
  const MediaStatus({
    required this.revision,
    this.playing,
    this.seconds,
    this.duration,
    this.speed = 1,
    this.ad = false,
    this.volume,
    this.hasVideo = false,
    this.title,
    this.reloadIssue,
  });
  final int revision;
  final String? title, reloadIssue;
  final bool? playing;
  final double? seconds, duration;
  final double speed;
  final bool ad, hasVideo;
  final CastVolume? volume;

  bool get canSeek =>
      hasVideo &&
      !ad &&
      seconds != null &&
      duration != null &&
      duration! > 0 &&
      seconds! >= 0 &&
      seconds! < duration!;
  Map<String, Object?> toMap() => {
    'revision': revision,
    'title': title,
    'reloadIssue': reloadIssue,
    'playing': playing,
    'seconds': seconds,
    'duration': duration,
    'speed': speed,
    'ad': ad,
    'hasVideo': hasVideo,
    'volume': volume?.level,
    'muted': volume?.muted,
  };
  factory MediaStatus.from(Map data) => MediaStatus(
    revision: data['revision'] as int,
    title: data['title'] as String?,
    reloadIssue: data['reloadIssue'] as String?,
    playing: data['playing'] as bool?,
    seconds: (data['seconds'] as num?)?.toDouble(),
    duration: (data['duration'] as num?)?.toDouble(),
    speed: (data['speed'] as num?)?.toDouble() ?? 1,
    ad: data['ad'] == true,
    hasVideo: data['hasVideo'] == true,
    volume: data['volume'] is num
        ? (
            level: (data['volume'] as num).toDouble(),
            muted: data['muted'] == true,
          )
        : null,
  );
}
