/// Result of interpreting a user- or owner-supplied web address.
sealed class DemoUrl {
  DemoUrl();
}

/// The address is safe to open in the in-app browser.
class DemoUrlOk extends DemoUrl {
  final Uri uri;

  /// True when a missing scheme had to be supplied, so the caller can say so.
  final bool schemeWasAdded;

  DemoUrlOk(this.uri, {this.schemeWasAdded = false});
}

/// The address cannot be opened, with a sentence to show the user.
class DemoUrlInvalid extends DemoUrl {
  final String message;

  DemoUrlInvalid(this.message);
}

/// Schemes that must never be handed to a WebView.
///
/// `javascript:` and `data:` can execute script in the page context, and
/// `file:`/`content:` reach the device's own storage. They are rejected before
/// anything is loaded, not after.
Set<String> kBlockedDemoSchemes = {
  'javascript',
  'data',
  'file',
  'content',
  'blob',
  'about',
  'intent',
};

/// Interprets a demo address typed by the owner.
///
/// Pure and total, so it is unit-testable without a network or a WebView:
///
///  * surrounding whitespace is trimmed
///  * an address with a hostname but no scheme gains `https://` — the safe
///    default, never `http://`
///  * `http` and `https` are accepted; anything else is refused
///  * a blocked scheme is refused even when it has a hostname
///  * malformed input returns a message instead of throwing
DemoUrl parseDemoUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return DemoUrlInvalid('This project has no demo link.');
  }

  if (trimmed.contains(RegExp(r'\s'))) {
    return DemoUrlInvalid('That link contains spaces and is not valid.');
  }

  Uri uri;
  try {
    uri = Uri.parse(trimmed);
  } on FormatException {
    return DemoUrlInvalid('That does not look like a valid link.');
  }

  var schemeAdded = false;

  if (!uri.hasScheme) {
    // A bare host such as `example.com` parses with an empty scheme and no
    // host. Treating it as a host is what the owner meant; anything else (a
    // relative path, a stray word) has no host and is refused rather than
    // guessed at.
    //
    // A single label with no dot cannot be a public host, so it is refused.
    // Note that `index.html` IS syntactically a valid hostname and is accepted
    // as one: without a TLD list it cannot be told apart from a real intranet
    // host, and inventing a blocklist would be worse. A host that does not
    // resolve simply fails to load, and the browser screen says so.
    final looksLikeHost =
        uri.host.isNotEmpty ||
        RegExp(
          // host(.host)* optionally followed by a path
          r'^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+(/[^\s]*)?$',
        ).hasMatch(trimmed);
    if (!looksLikeHost) {
      return DemoUrlInvalid(
        'That does not look like a valid web address.',
      );
    }
    uri = Uri.parse('https://$trimmed');
    schemeAdded = true;
  }

  final scheme = uri.scheme.toLowerCase();
  if (kBlockedDemoSchemes.contains(scheme)) {
    return DemoUrlInvalid('That kind of link cannot be opened here.');
  }
  if (scheme != 'http' && scheme != 'https') {
    return DemoUrlInvalid('Only http and https links can be opened.');
  }
  if (uri.host.isEmpty) {
    return DemoUrlInvalid('That link is missing a website address.');
  }

  return DemoUrlOk(uri, schemeWasAdded: schemeAdded);
}
