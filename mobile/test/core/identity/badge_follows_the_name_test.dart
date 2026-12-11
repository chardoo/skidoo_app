import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/models/photos/Photo.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';

/// Wherever a creator's name goes, the tick goes.
///
/// A badge that shows on the feed and not in the viewer does not read as
/// "verified on some screens" — it reads as the badge being unreliable, and
/// the screen it is missing from is whichever one the viewer happens to be
/// on. The server sends it with every payload that names somebody (pinned by
/// `main/tests/test_verification_badges.py`); these pin that the models carry
/// it through.
void main() {
  group('a photo carries its creator\'s badge', () {
    test('from the feed\'s spelling of it', () {
      // `verified` is what the feed shapes send.
      final photo = Photo.fromMap({
        'id': 'p1',
        'url': 'https://cdn.test/p1.jpg',
        'event': const {'id': 'e1', 'eventName': 'Harvest'},
        'user': const {
          'id': 'u1',
          'name': 'Mensah Studios',
          'username': 'yawmensah4821',
          'verified': true,
          'verification': 'press',
        },
      });

      expect(photo.photographerVerified, isTrue);
      expect(photo.photographerVerificationCategory, 'press');
    });

    test('and from the column\'s own name', () {
      // `verified_by_admin` is what `verification_badges.fields` emits. A
      // reader that knew only one spelling drew a plain row for a verified
      // creator on half the screens.
      final photo = Photo.fromMap({
        'id': 'p1',
        'url': 'https://cdn.test/p1.jpg',
        'event': const {'id': 'e1', 'eventName': 'Harvest'},
        'user': const {
          'id': 'u1',
          'name': 'Mensah Studios',
          'verified_by_admin': true,
          'verification_category': 'studio',
        },
      });

      expect(photo.photographerVerified, isTrue);
      expect(photo.photographerVerificationCategory, 'studio');
    });

    test('a verified creator with no category wears the plain tick', () {
      // Everyone verified before categories existed. Null is not "unverified"
      // — it is "the tick they have always had".
      final photo = Photo.fromMap({
        'id': 'p1',
        'url': 'https://cdn.test/p1.jpg',
        'event': const {'id': 'e1', 'eventName': 'Harvest'},
        'user': const {'id': 'u1', 'name': 'A', 'verified': true},
      });

      expect(photo.photographerVerified, isTrue);
      expect(photo.photographerVerificationCategory, isNull);
    });

    test('an unverified creator claims nothing', () {
      final photo = Photo.fromMap({
        'id': 'p1',
        'url': 'https://cdn.test/p1.jpg',
        'event': const {'id': 'e1', 'eventName': 'Harvest'},
        'user': const {'id': 'u1', 'name': 'A'},
      });

      expect(photo.photographerVerified, isFalse);
      expect(photo.photographerVerificationCategory, isNull);
    });

    test('a payload that says nothing about it does not invent a tick', () {
      // An endpoint that does not embed the owner. Drawing a badge from an
      // absent field would be the platform making a claim nobody made.
      final photo = Photo.fromMap({
        'id': 'p1',
        'url': 'https://cdn.test/p1.jpg',
        'event': const {'id': 'e1', 'eventName': 'Harvest'},
      });

      expect(photo.photographerVerified, isFalse);
    });
  });

  test('a feed card carries both the handle and the badge', () {
    // The two travel together because they are drawn together: the handle is
    // the line and the tick sits beside it.
    final event = EventDiscovery.fromMap(const {
      'id': 'e1',
      'eventName': 'Harvest',
      'user': {
        'id': 'u1',
        'name': 'Mensah Studios',
        'username': 'yawmensah4821',
        'verified': true,
      },
    });

    expect(event.photographerUsername, 'yawmensah4821');
    expect(event.photographerVerified, isTrue);
  });
}
