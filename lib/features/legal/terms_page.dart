import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Terms of Use'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Terms of Use',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Student Project App · Effective 1 November 2026 (Draft)',
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.colorScheme.error.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Draft Notice',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.error,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'This is a draft prepared for review, not legal advice. Certain fields (such as contact email, legal name / business, address, and governing law) are currently pending business and legal approval.',
                  style: TextStyle(fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _buildSection(
            theme,
            '1. Who these terms are between',
            'These terms are between you and the app operator ("we", "us"), the operator of Student Project App (the "app"). By creating an account or using the app you agree to them. If you do not agree, do not use the app.',
          ),
          _buildSection(
            theme,
            '2. Who the app is for',
            'The app is intended for college students and adults. You must be at least 13 years old, and at least 18 to enter into a paid agreement. The app is not directed at children under 13.',
          ),
          _buildSection(
            theme,
            '3. What the app is, and what it is not',
            'The app is a project development and learning service. It lets you browse reference implementations, learning material and example projects that we have built, save the ones you like, and ask us to build a new project around a topic of your choice. You can then discuss scope, price and deadlines with us in an in-app chat.\n\nAcademic integrity is your responsibility:\nEverything in this app is reference and learning material. It is provided so you can study how a system is built, understand the subject, and ask for guidance. How you use it is entirely your responsibility. You are responsible for complying with your college or university\'s academic integrity, plagiarism and submission rules, and for the consequences of your own submission. We do not guarantee any grade, mark or result.',
          ),
          _buildSection(
            theme,
            '4. Your account',
            '• You need a Google account to sign in. You are responsible for activity that happens under your account.\n• Give true information, and keep your profile reasonably accurate.\n• You must not share your account or let anyone else use it.\n• You can delete your account at any time from Profile → Delete account.',
          ),
          _buildSection(
            theme,
            '5. Acceptable use',
            'You must not use the app to:\n• break any law, or infringe anyone else\'s rights;\n• upload malware, or content that is illegal, abusive, or that you do not have the right to share;\n• harass, spam, or impersonate anyone;\n• attempt to access another person\'s account or data, probe the service programmatically, or interfere with its operation.',
          ),
          _buildSection(
            theme,
            '6. Requests, pricing and payment',
            'A project request is a request for us to build something. Sending a request is not a contract: nothing is committed until we confirm the scope and price in the chat. Payment is arranged outside the app, in the chat.',
          ),
          _buildSection(
            theme,
            '7. Contact',
            'For questions regarding these terms, please contact us via the in-app Help & Support or chat.',
          ),
        ],
      ),
    );
  }

  Widget _buildSection(ThemeData theme, String title, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
