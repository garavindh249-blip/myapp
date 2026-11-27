import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy Policy'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Privacy Policy',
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
                  'This is a draft prepared for review, not legal advice. Certain fields (such as contact email, legal name / business, and address) are currently pending business and legal approval.',
                  style: TextStyle(fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _buildSection(
            theme,
            '1. Who we are',
            'Student Project App ("the app", "we", "us") is published by the app operator (legal name/business pending approval). We are the data controller for the personal data described here.',
          ),
          _buildSection(
            theme,
            '2. Who this applies to',
            'This policy applies to the Student Project App mobile app and web version. It is written for college students and adults. If you are under 13, do not create an account.',
          ),
          _buildSection(
            theme,
            '3. What we collect, and why',
            '• Google Sign-In: We receive your name, email address and profile photo. We do not store your Google password.\n• Profile details: Name, school/college, and department entered during setup.\n• Project requests: Title, description, submission date, and profile details.\n• Chat and attachments: Messages and uploaded attachments stored for conversations.\n• Push notifications: Device push notification token for message and request updates.\n• Technical data: Standard technical info processed by Firebase and Supabase.',
          ),
          _buildSection(
            theme,
            '4. What we do NOT collect',
            '• No advertising or marketing data.\n• No contacts, photos library, location, or microphone access (except microphone while recording a voice note).\n• No payment card details (purchases arranged in chat).\n• We never sell your personal data.',
          ),
          _buildSection(
            theme,
            '5. Who we share it with',
            'We share data with trusted infrastructure providers:\n• Google (Firebase Authentication, Cloud Firestore, Cloud Messaging)\n• Supabase (server functions for attachments and notifications)',
          ),
          _buildSection(
            theme,
            '6. Contact',
            'For privacy inquiries, please contact us via in-app Help & Support.',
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
