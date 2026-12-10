import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/models/chat/chat_room.dart';

/// A conversation with the Picco team cannot be blocked or muted.
///
/// An admin writes because something needs saying — an account about to be
/// suspended, a payout held, a report made about somebody's work. Closing
/// the channel is a way of not being told while the consequence arrives
/// anyway, so the server refuses both (`chat/app/core/staff.py`). What is
/// pinned here is the app recognising such a conversation at all, which is
/// what keeps it from offering a control that would only come back refused.
ChatParticipant person(String role) => ChatParticipant(
      userId: 'u1',
      userRole: role,
      joinedAt: DateTime(2026, 12, 10),
    );

ChatRoom roomWith(List<String> roles) => ChatRoom(
      id: 'r1',
      type: RoomType.direct,
      createdAt: DateTime(2026, 12, 10),
      participants: [
        for (var i = 0; i < roles.length; i++)
          ChatParticipant(
            userId: 'u$i',
            userRole: roles[i],
            joinedAt: DateTime(2026, 12, 10),
          ),
      ],
    );

void main() {
  group('who the app treats as staff', () {
    test('both kinds of admin', () {
      // It was `superAdmin` alone on the block path, which protected one
      // person and left every other member of staff blockable — and the
      // recipient cannot tell the two apart.
      expect(person('superAdmin').isStaff, isTrue);
      expect(person('Admin').isStaff, isTrue);
    });

    test('and nobody else', () {
      for (final role in ['user', 'photographer', 'client', '']) {
        expect(person(role).isStaff, isFalse, reason: role);
      }
    });

    test('in the casing the server actually sends', () {
      // **The bug this closes.** The app tested for lowercase `'admin'`,
      // which the server has never sent — so an Admin's room wore no badge
      // and the Block button was offered on it. Matching loosely would be
      // the opposite mistake: a role from somewhere else becoming staff.
      expect(person('Admin').isStaff, isTrue);
      expect(person('admin').isStaff, isFalse);
      expect(person('ADMIN').isStaff, isFalse);
      expect(person('superadmin').isStaff, isFalse);
    });

    test('the list is the same one the server enforces', () {
      // `STAFF_ROLES` in chat/app/core/staff.py. Two lists that disagree is
      // a Block button the app draws and the server refuses.
      expect(kStaffRoles, {'Admin', 'superAdmin'});
    });
  });

  group('a room is an admin conversation by who is in it', () {
    test('an Admin in it is enough', () {
      // There is no room *type* for one: an admin DM is an ordinary `direct`
      // room so it lands in the normal list. The participants are the only
      // thing that says so.
      expect(roomWith(['user', 'Admin']).hasAdminParticipant, isTrue);
      expect(roomWith(['user', 'superAdmin']).hasAdminParticipant, isTrue);
    });

    test('an ordinary DM is not', () {
      expect(roomWith(['user', 'photographer']).hasAdminParticipant, isFalse);
    });

    test('and lowercase does not make one', () {
      // The old predicate accepted this and nothing else, which is why it
      // never fired.
      expect(roomWith(['user', 'admin']).hasAdminParticipant, isFalse);
    });
  });
}
