import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/identity/creator_label.dart';

/// Who somebody is called, away from their own profile.
///
/// Every list on the platform — the feed, Following, search, saved albums,
/// the viewer's meta bar — prints the handle. The full name belongs to the
/// one screen that is about the person rather than the post.
///
/// Mirrors `handle()` in `main/app/utils/display_name.py`. The two have to
/// agree: the server decides what travels and this decides what is drawn.
void main() {
  group('the identity line', () {
    test('is the handle when there is one', () {
      expect(
        creatorLabel(username: 'yawmensah4821', name: 'Mensah Studios'),
        'yawmensah4821',
      );
    });

    test('falls back to the name when there is not', () {
      // The column is nullable and accounts predating it have none. A card
      // naming nobody is worse than one showing a full name, which is what
      // every screen showed before handles existed.
      expect(creatorLabel(username: null, name: 'Mensah Studios'),
          'Mensah Studios');
      expect(creatorLabel(username: '', name: 'Mensah Studios'),
          'Mensah Studios');
      expect(creatorLabel(username: '   ', name: 'Mensah Studios'),
          'Mensah Studios');
    });

    test('never publishes an address', () {
      // `username` is generated from the email and a few rows still hold the
      // address itself. Printing the local part under an avatar would put
      // somebody's address in front of every stranger scrolling the feed.
      expect(creatorLabel(username: 'yaw@gmail.com', name: 'Mensah Studios'),
          'Mensah Studios');
    });

    test('is empty only when there is genuinely nothing', () {
      expect(creatorLabel(username: null, name: null), '');
    });
  });

  group('the handle on its own', () {
    test('is null when there is none, so no `@` is drawn', () {
      // The reason this is separate from the line above: falling back to a
      // name here would print `@Mensah Studios`, which is not an address
      // anybody can use.
      expect(creatorHandle(null), isNull);
      expect(creatorHandle(''), isNull);
      expect(creatorHandle('yaw@gmail.com'), isNull);
    });

    test('is the handle, trimmed, when there is one', () {
      expect(creatorHandle(' yawmensah4821 '), 'yawmensah4821');
      expect(hasCreatorHandle('yawmensah4821'), isTrue);
      expect(hasCreatorHandle(null), isFalse);
    });
  });

  test('the two agree about what counts as a handle', () {
    // A row that styled the handle differently from a name would otherwise be
    // able to disagree with the line it is styling.
    for (final u in ['yawmensah4821', '', null, 'yaw@gmail.com', '  ']) {
      final label = creatorLabel(username: u, name: 'Mensah Studios');
      expect(label == creatorHandle(u), hasCreatorHandle(u), reason: '$u');
    }
  });
}
