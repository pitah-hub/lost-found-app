import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/app/providers.dart';
import 'package:find_it/features/legal/legal_documents.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher_string.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0B1424) : const Color(0xFFF8F9FA);
    final bgAccent = isDark ? const Color(0xFF16233A) : const Color(0xFFEFF3F9);
    final appBarBg = isDark ? const Color(0xFF0F1C30) : const Color(0xFFF2F5FB);
    final sectionBg = isDark ? const Color(0xFF1A2740) : Colors.white;
    final sectionBorder = isDark
        ? const Color(0xFF2B3D5D)
        : const Color(0xFFD4DEEE);
    final titleColor = isDark
        ? const Color(0xFFE7F0FC)
        : const Color(0xFF111827);
    final bodyColor = isDark
        ? const Color(0xFFC8D7EC)
        : const Color(0xFF475467);
    final themeMode = ref.watch(themeModeProvider);
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: const Text('Settings'),
        backgroundColor: appBarBg,
        foregroundColor: titleColor,
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [bg, bgAccent, bg],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(
            listTileTheme: ListTileThemeData(
              textColor: titleColor,
              iconColor: bodyColor,
              subtitleTextStyle: TextStyle(color: bodyColor),
            ),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: [
              _SettingsSection(
                title: 'Account',
                backgroundColor: sectionBg,
                borderColor: sectionBorder,
                titleColor: titleColor,
                children: [
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: const Text('Edit Profile'),
                    subtitle: Text(
                      _text(profile?['name']).isEmpty
                          ? 'Update your profile details'
                          : _text(profile?['name']),
                    ),
                    onTap: () => _showEditProfileDialog(context, ref, profile),
                  ),
                  ListTile(
                    leading: const Icon(Icons.lock_outline),
                    title: const Text('Change Password'),
                    onTap: () => _sendPasswordReset(context, ref),
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.logout_rounded,
                      color: Color(0xFF4361EE),
                    ),
                    title: const Text('Log Out'),
                    onTap: () => _logout(context, ref),
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.delete_outline,
                      color: Color(0xFFFF6B6B),
                    ),
                    title: const Text(
                      'Delete Account',
                      style: TextStyle(color: Color(0xFFFF6B6B)),
                    ),
                    onTap: () => _requestDeleteAccount(context, ref),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SettingsSection(
                title: 'Notifications',
                backgroundColor: sectionBg,
                borderColor: sectionBorder,
                titleColor: titleColor,
                children: [
                  SwitchListTile(
                    value: _notificationPref(
                      profile,
                      key: 'appPush',
                      fallback: ref.watch(appPushNotificationsEnabledProvider),
                    ),
                    onChanged: (value) {
                      ref
                              .read(
                                appPushNotificationsEnabledProvider.notifier,
                              )
                              .state =
                          value;
                      _setNotificationPreference(
                        context,
                        ref,
                        key: 'appPush',
                        value: value,
                      );
                    },
                    title: const Text('App Notifications'),
                  ),
                  SwitchListTile(
                    value: _notificationPref(
                      profile,
                      key: 'email',
                      fallback: ref.watch(emailNotificationsEnabledProvider),
                    ),
                    onChanged: (value) {
                      ref
                              .read(emailNotificationsEnabledProvider.notifier)
                              .state =
                          value;
                      _setNotificationPreference(
                        context,
                        ref,
                        key: 'email',
                        value: value,
                      );
                    },
                    title: const Text('Email Notifications'),
                  ),
                  SwitchListTile(
                    value: _notificationPref(
                      profile,
                      key: 'matchAlerts',
                      fallback: ref.watch(matchAlertsEnabledProvider),
                    ),
                    onChanged: (value) {
                      ref.read(matchAlertsEnabledProvider.notifier).state =
                          value;
                      _setNotificationPreference(
                        context,
                        ref,
                        key: 'matchAlerts',
                        value: value,
                      );
                    },
                    title: const Text('Match Alerts'),
                  ),
                  SwitchListTile(
                    value: _notificationPref(
                      profile,
                      key: 'claimUpdates',
                      fallback: ref.watch(claimUpdatesEnabledProvider),
                    ),
                    onChanged: (value) {
                      ref.read(claimUpdatesEnabledProvider.notifier).state =
                          value;
                      _setNotificationPreference(
                        context,
                        ref,
                        key: 'claimUpdates',
                        value: value,
                      );
                    },
                    title: const Text('Claim Updates'),
                  ),
                  SwitchListTile(
                    value: _notificationPref(
                      profile,
                      key: 'chatMessages',
                      fallback: ref.watch(chatMessagesEnabledProvider),
                    ),
                    onChanged: (value) {
                      ref.read(chatMessagesEnabledProvider.notifier).state =
                          value;
                      _setNotificationPreference(
                        context,
                        ref,
                        key: 'chatMessages',
                        value: value,
                      );
                    },
                    title: const Text('Chat Messages'),
                  ),
                  SwitchListTile(
                    value: _notificationPref(
                      profile,
                      key: 'meetupReminders',
                      fallback: ref.watch(meetupRemindersEnabledProvider),
                    ),
                    onChanged: (value) {
                      ref.read(meetupRemindersEnabledProvider.notifier).state =
                          value;
                      _setNotificationPreference(
                        context,
                        ref,
                        key: 'meetupReminders',
                        value: value,
                      );
                    },
                    title: const Text('Meetup Reminders'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SettingsSection(
                title: 'Appearance',
                backgroundColor: sectionBg,
                borderColor: sectionBorder,
                titleColor: titleColor,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_outlined),
                          label: Text('Dark Mode'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_outlined),
                          label: Text('Light Mode'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.phone_android_outlined),
                          label: Text('System Default'),
                        ),
                      ],
                      selected: {themeMode},
                      onSelectionChanged: (value) {
                        ref.read(themeModeProvider.notifier).state =
                            value.first;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SettingsSection(
                title: 'About',
                backgroundColor: sectionBg,
                borderColor: sectionBorder,
                titleColor: titleColor,
                children: [
                  ListTile(
                    leading: const Icon(Icons.article_outlined),
                    title: const Text('Terms & Conditions'),
                    onTap: () => _showSimpleInfo(
                      context,
                      title: 'Terms & Conditions',
                      content: termsAndConditionsText,
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.privacy_tip_outlined),
                    title: const Text('Privacy Policy'),
                    onTap: () => _showSimpleInfo(
                      context,
                      title: 'Privacy Policy',
                      content: privacyPolicyText,
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.support_agent_outlined),
                    title: const Text('Contact Support'),
                    subtitle: Text(
                      supportEmail,
                      style: TextStyle(color: bodyColor),
                    ),
                    onTap: () => _contactSupport(context, ref),
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('App Version'),
                    trailing: Text(
                      '1.0.0+1',
                      style: TextStyle(color: bodyColor),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showEditProfileDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic>? profile,
  ) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    if (user == null) return;

    final nameController = TextEditingController(
      text: _text(profile?['name']).isEmpty
          ? _text(user.displayName)
          : _text(profile?['name']),
    );

    final nextName = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Edit Profile'),
          content: TextField(
            controller: nameController,
            decoration: const InputDecoration(labelText: 'Display Name'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, nameController.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    nameController.dispose();

    if (nextName == null || nextName.isEmpty) return;

    try {
      await ref.read(firestoreProvider).collection('users').doc(user.uid).set({
        'name': nextName,
      }, SetOptions(merge: true));
      await user.updateDisplayName(nextName);
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Profile updated.')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Update failed: $e')));
    }
  }

  Future<void> _sendPasswordReset(BuildContext context, WidgetRef ref) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    final email = user?.email;
    if (email == null || email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No email found for this account.')),
      );
      return;
    }
    try {
      await ref.read(firebaseAuthProvider).sendPasswordResetEmail(email: email);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Password reset link sent to $email')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not send reset link: $e')));
    }
  }

  Future<void> _requestDeleteAccount(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    if (user == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete Account'),
          content: const Text(
            'This submits an account deletion request and signs you out.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      await ref.read(firestoreProvider).collection('users').doc(user.uid).set({
        'deletionRequestedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await ref.read(authRepositoryProvider).signOut();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Deletion request submitted.')),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to request deletion: $e')));
    }
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log Out'),
        content: const Text('Do you want to sign out from this account?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (!context.mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Sign out failed: $e')));
    }
  }

  bool _notificationPref(
    Map<String, dynamic>? profile, {
    required String key,
    required bool fallback,
  }) {
    final prefs = profile?['notificationPrefs'];
    if (prefs is Map && prefs[key] is bool) {
      return prefs[key] as bool;
    }
    return fallback;
  }

  Future<void> _setNotificationPreference(
    BuildContext context,
    WidgetRef ref, {
    required String key,
    required bool value,
  }) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    if (user == null) return;

    try {
      await ref.read(firestoreProvider).collection('users').doc(user.uid).set({
        'notificationPrefs': {key: value},
      }, SetOptions(merge: true));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update notification setting: $e')),
      );
    }
  }

  Future<void> _contactSupport(BuildContext context, WidgetRef ref) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    final subject = Uri.encodeComponent('Found it Support Request');
    final body = Uri.encodeComponent(
      'Hello Support,\n\nIssue:\n\nUser UID: ${user?.uid ?? 'unknown'}\nUser Email: ${user?.email ?? 'unknown'}\n',
    );
    final uri = 'mailto:$supportEmail?subject=$subject&body=$body';

    final opened = await launchUrlString(uri);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No email app found on this device.')),
      );
    }
  }

  void _showSimpleInfo(
    BuildContext context, {
    required String title,
    required String content,
  }) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(child: SelectableText(content)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.backgroundColor,
    required this.borderColor,
    required this.titleColor,
    required this.children,
  });

  final String title;
  final Color backgroundColor;
  final Color borderColor;
  final Color titleColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Text(
              title,
              style: TextStyle(
                color: titleColor,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

String _text(dynamic value) => (value ?? '').toString().trim();
