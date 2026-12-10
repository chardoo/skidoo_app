/// The slideshow does not take a photograph off the screen for a spinner.
///
/// A swipe and an automatic slide ask different questions, and for a while
/// they shared an answer. [canAdvance] lets the carousel move whenever the
/// slide being *left* has loaded — which is right for a reader who has just
/// swiped and is owed a response, and wrong for a timer: the photo somebody
/// was looking at went away on a four-second clock and was replaced by a
/// loading state nobody had asked for.
///
/// So the automatic paths ask [canAutoAdvance] instead, which wants the next
/// slide to have genuinely *arrived* — and specifically not to have been
/// waved through by [kReadinessCeiling], whose whole job is to stop a reader
/// being pinned. Nobody is pinned by a slideshow that waits; they can swipe.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/features/discovery/presentation/utils/media_readiness.dart';

const _url = 'https://res.cloudinary.com/demo/image/upload/a.jpg';

/// A warm that never comes back — the request that has gone out and hangs,
/// which is the state the ceiling exists for and the state this is about.
Future<void> _neverSettles(BuildContext _, String __, double ___) =>
    Completer<void>().future;

/// `track` wants a BuildContext only to hand to the warmer, and every warmer
/// here ignores it — but it has to be a real one.
Future<BuildContext> _aContext(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  return tester.element(find.byType(SizedBox));
}

void main() {
  group('the rule', () {
    test('a swipe may leave a loaded slide for an unloaded one', () {
      // Unchanged, and the reason the two rules had to be separated rather
      // than the one tightened: this is an ordinary swipe into an ordinary
      // spinner, and refusing it would make a slow connection unusable.
      expect(canAdvance(currentResolved: true, nextResolved: false), isTrue);
    });

    test('the slideshow may not', () {
      expect(canAutoAdvance(nextArrived: false), isFalse);
      expect(canAutoAdvance(nextArrived: true), isTrue);
    });
  });

  group('what counts as arrived', () {
    testWidgets('a slide whose warm has come back', (tester) async {
      final done = Completer<void>();
      final readiness = MediaReadiness(
        warmer: (_, __, ___) => done.future,
        ceiling: const Duration(seconds: 30),
      );
      addTearDown(readiness.dispose);

      readiness.track(await _aContext(tester), _url, logicalWidth: 400);
      expect(readiness.hasArrived(_url), isFalse,
          reason: 'still in flight — the slideshow waits');

      done.complete();
      await tester.pump(Duration.zero);
      expect(readiness.hasArrived(_url), isTrue);
    });

    testWidgets('a slide the ceiling gave up on has NOT arrived',
        (tester) async {
      // **The bug, in one assertion.** The gate opens — a reader must never
      // be stuck — but "we stopped waiting" is not "it is here", and only one
      // of those is worth replacing a photograph with a spinner for.
      final readiness = MediaReadiness(
        warmer: _neverSettles,
        ceiling: const Duration(milliseconds: 10),
      );
      addTearDown(readiness.dispose);

      readiness.track(await _aContext(tester), _url, logicalWidth: 400);
      await tester.pump(const Duration(milliseconds: 30));

      expect(readiness.isResolved(_url), isTrue,
          reason: 'a swipe is never pinned by a dead connection');
      expect(readiness.hasArrived(_url), isFalse,
          reason: 'but the slideshow has nothing to move to yet');
    });

    testWidgets('the photo landing after the ceiling releases the slideshow',
        (tester) async {
      // The slide is held, the image finally arrives, and the carousel has to
      // start moving again on its own — otherwise "wait" would mean "stop".
      final done = Completer<void>();
      final readiness = MediaReadiness(
        warmer: (_, __, ___) => done.future,
        ceiling: const Duration(milliseconds: 10),
      );
      addTearDown(readiness.dispose);

      var announcements = 0;
      readiness.addListener(() => announcements++);

      readiness.track(await _aContext(tester), _url, logicalWidth: 400);
      await tester.pump(const Duration(milliseconds: 30));
      expect(readiness.hasArrived(_url), isFalse);

      done.complete();
      await tester.pump(Duration.zero);

      expect(readiness.hasArrived(_url), isTrue);
      expect(announcements, greaterThanOrEqualTo(2),
          reason: 'the late arrival has to be announced, not swallowed as a '
              'URL already in the resolved set');
    });

    test('a failed photo counts as arrived, so the slideshow goes on', () {
      // It is never coming. Holding for it would stop the carousel for good,
      // which is worse than moving onto a slide that shows its error.
      final readiness = MediaReadiness(
        warmer: (_, __, ___) => Future<void>.error(Exception('404')),
        ceiling: const Duration(seconds: 30),
      );
      addTearDown(readiness.dispose);

      readiness.markResolved(_url);
      expect(readiness.hasArrived(_url), isTrue);
    });

    test('a slide with nothing to warm counts as arrived', () {
      // A video, usually: no still to derive, so it can never resolve, so it
      // must never be the thing that stops the carousel.
      final readiness = MediaReadiness(ceiling: const Duration(seconds: 30));
      addTearDown(readiness.dispose);

      expect(readiness.hasArrived(null), isTrue);
    });
  });
}
