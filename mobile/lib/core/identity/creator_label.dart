/// What to call somebody on a screen, and the one place that decides.
///
/// Two questions, and they have different answers on different screens:
///
///   * **Who is this, on this platform?** — a feed card, a Following row, a
///     search result, a saved album, the viewer's meta bar. The answer is
///     their handle: `yawmensah4821`, the thing that is theirs and nobody
///     else's.
///   * **Who is this person?** — their own profile, and only there. The
///     answer is their name.
///
/// Mirrors `handle()` in `main/app/utils/display_name.py`, which is the same
/// rule on the server; the server sends both fields and this picks. It is
/// deliberately not the server picking: the fallback below depends on whether
/// the caller is about to put an `@` in front, and only the caller knows that.
///
/// **One module because the fallback is the easy part to get wrong.** A
/// handle is nullable — accounts predating the column have none — so every
/// one of the dozen screens doing this would need the same `isEmpty` branch,
/// and the one that forgot would render a card with no identity on it at all.
library;

/// The identity line for somebody, anywhere but their own profile.
///
/// Their handle where there is one, their name otherwise. Never blank when a
/// name was given: a card naming nobody is worse than one showing a full
/// name, which is what every screen showed before handles existed.
String creatorLabel({required String? username, required String? name}) {
  final handle = (username ?? '').trim();
  // An address is not a handle. `username` is generated from the email and a
  // few rows still hold the address itself; the server blanks those rather
  // than publishing them, and this is the same guard for a payload that
  // predates it.
  if (handle.isNotEmpty && !handle.contains('@')) return handle;
  return (name ?? '').trim();
}

/// The handle on its own, or null when there is none.
///
/// For the places that prefix an `@` — a search row's subtitle, a mention.
/// Separate from [creatorLabel] precisely because of that prefix: falling
/// back to a name here would print `@Mensah Studios`, which is not an address
/// anybody can use.
String? creatorHandle(String? username) {
  final handle = (username ?? '').trim();
  if (handle.isEmpty || handle.contains('@')) return null;
  return handle;
}

/// Whether [creatorLabel] would answer with a real handle rather than a name.
///
/// For a row that styles the two differently — a handle set in a lighter
/// weight, say — without having to compare the two strings to find out which
/// it got.
bool hasCreatorHandle(String? username) => creatorHandle(username) != null;
