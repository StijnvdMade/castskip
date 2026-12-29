import '../monitor/model.dart';

/// Lounge form keys are numbered together, including read-only requests.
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
        '_currentIndex': '${listId == null ? -1 : index ?? -1}',
        '_listId': ?listId,
        '_audioOnly': 'false',
      };
  final Action action;
  final Map<String, String> fields;
  Map<String, String> body(int number) => {
    'count': '1',
    for (final field in fields.entries) 'req$number${field.key}': field.value,
  };
}
