/// Every user-visible string for the About / Help pages lives here so it can
/// be edited without touching a widget.
///
/// Nothing in this file is a claim about ratings, counts or guarantees.
class AppInfo {
  AppInfo._();

  static const String appName = 'Project 24';

  // CHANGE (Step 9): was 'Ready-made student projects, made simple.'
  //
  // REWORDED FOR THE PLAY STORE, NOT TO EVADE POLICY. The old wording led with
  // "ready-made", which is the phrase most likely to read as selling finished
  // assignments. This leads with what we actually do — we build projects to a
  // student's specification and share reference material. The Terms make the
  // same honest distinction and put academic-integrity responsibility on the
  // user.
  //
  // IMPORTANT: this wording only helps if it is TRUE of the app. Do not use it
  // to describe something it does not do.
  static const String tagline =
      'Project development, reference material and guidance for students.';

  // CHANGE (Step 9): every "school" reference removed.
  //
  // "School" implied homework sold to minors. Google Play requires the target
  // audience to be 18+ for this service (see the Terms), so the copy now says
  // "college and university" only. If you later decide to serve school
  // students too, this text AND the target audience AND the Terms must change
  // together — and note that minors raise the Children/Families policy
  // requirements.
  static const String description =
      'Browse reference projects built by the developer, save the ones you '
      'like, and request a new project built around your own topic and '
      'specification. Chat directly in the app to agree scope, price and '
      'deadlines. Everything here is material to study and adapt — you are '
      'responsible for complying with your college rules.';

  static const String madeFor = 'Made for college students and adults';

  // -------------------------------------------------------------------------
  // Legal pages (Step 9).
  //
  // Served from Firebase Hosting out of the docs/ folder. These three URLs are
  // declared in the Play Console (privacy policy, and the data deletion URL
  // Google requires) and are opened by the About page via url_launcher.
  // -------------------------------------------------------------------------

  static const String privacyPolicyUrl =
      'https://student-project-app-4827.web.app/privacy.html';

  static const String termsOfUseUrl =
      'https://student-project-app-4827.web.app/terms.html';

  static const String deleteAccountUrl =
      'https://student-project-app-4827.web.app/delete-account.html';

  /// Shown at the bottom of the About page. Read from the app so the two never
  /// disagree.
  static String get versionLabel => 'Version 1.0.0 (1)';

  /// Set to an international format number (for example '919876543210', with
  /// no "+" and no spaces) to show a WhatsApp button on Help & Support.
  /// Left empty on purpose: the button stays hidden until you fill it in.
  static const String supportWhatsappNumber = '';

  static const String whatsappLabel = 'Chat on WhatsApp';

  /// Optional note under the WhatsApp button.
  static const String whatsappNote =
      'We usually reply the same day during working hours.';

  /// Five questions, short answers, plain language.
  ///
  /// CHANGE (Step 9): "ready project" / "ready-made" replaced throughout, and an
  /// academic-integrity question added as the first entry. Answering it plainly
  /// in the app is both honest and better for review than leaving a student to
  /// discover the position only after paying.
  static final List<Faq> faq = [
    Faq(
      question: 'Is this allowed for my submission?',
      answer:
          'Everything here is reference and learning material: work built to '
          'your specification so you can study how it is done, and guidance '
          'while you build. How you use it is your responsibility, and you '
          'must follow your college or university rules. If your institution '
          'forbids third-party help, please do not use the app for that work.',
    ),
    Faq(
      question: 'How do I request a project?',
      answer:
          'Open Home, fill in the request form with your topic and your '
          'submission date, then send it. The developer replies in Messages.',
    ),
    Faq(
      question: 'How do I order one of the projects?',
      answer:
          'Open a project from Collection, tap Message and ask about it. You '
          'agree the price, the scope and the deadline in the chat first. '
          'When you pay, secure checkout opens in the app through Razorpay; '
          'this app does not ask you to enter or save card details in its own '
          'forms, and payment is confirmed by the server after checkout.',
    ),
    Faq(
      question: 'Can I get changes?',
      answer:
          'Yes. Tell me what to change and it will be updated. Agree the '
          'changes in the chat before you pay, so there are no surprises.',
    ),
    Faq(
      question: 'How long does it take?',
      answer:
          'It depends on the project. I will confirm a realistic date with '
          'you in the chat before starting.',
    ),
    Faq(
      question: 'What if I miss my submission date?',
      answer:
          'Tell me as early as you can. If we already know, we can usually '
          'help plan the work or adjust the scope.',
    ),
    Faq(
      question: 'I turned on notifications but still get nothing. Why?',
      answer:
          'Push is a per-device, per-account setting. Both people must turn '
          'notifications on on their own device — turning it on for you does '
          'not notify the other person, and it cannot be switched on from the '
          'chat. Also check your phone is not restricting the app in battery '
          'saving. The bell in the app always works, even with push off; it '
          'just will not alert you while the app is closed.',
    ),
    Faq(
      question: 'How do I delete my account?',
      answer:
          'Profile, then Delete account. The app shows exactly what is removed '
          'and what is kept before you confirm. The full steps are on the '
          'Delete account page linked below.',
    ),
  ];
}

/// One FAQ pair.
class Faq {
  final String question;
  final String answer;

  const Faq({required this.question, required this.answer});
}
