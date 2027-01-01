import '../monitor/model.dart';

/// Every one-command form has a local req0 and a session-wide offset.
enum Action { skip, reload, seek, correct, remote, append, refresh }

class LoungeCommand {
  const LoungeCommand.skip()
    : action = Action.skip,
      fields = const {'__sc': 'skipAd'};
  const LoungeCommand.refresh()
    : action = Action.refresh,
      fields = const {'__sc': 'getNowPlaying'};
  LoungeCommand.append(String videoId)
    : action = Action.append,
      fields = {'__sc': 'addVideo', '_videoId': videoId};
  LoungeCommand.seek(double end, {this.action = Action.seek})
    : fields = {'__sc': 'seekTo', '_newTime': '$end'};
  LoungeCommand.transport(MediaKey key)
    : action = Action.remote,
      fields = {
        '__sc': switch (key) {
          MediaKey.play ||
          MediaKey.pause ||
          MediaKey.previous ||
          MediaKey.next => key.name,
          _ => throw ArgumentError.value(key),
        },
      };
  LoungeCommand.reload(String id, int seconds, String? listId, int? index)
    : action = Action.reload,
      fields = {
        '__sc': 'setPlaylist',
        '_videoId': id,
        '_currentTime': '$seconds',
        '_currentIndex': '${index ?? -1}',
        '_listId': ?listId,
        '_audioOnly': 'false',
      };
  final Action action;
  final Map<String, String> fields;
  Map<String, String> body(int offset) => {
    'count': '1',
    'ofs': '$offset',
    for (final field in fields.entries) 'req0${field.key}': field.value,
  };
}
