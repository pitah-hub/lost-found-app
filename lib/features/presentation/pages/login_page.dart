import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:find_it/app/providers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/features/presentation/pages/signup_page.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _isLoading = true; _error = null; });

    try {
      final credential = await ref.read(authRepositoryProvider).signInWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );
      await _ensureUserProfile(credential.user);
    } on FirebaseAuthException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _ensureUserProfile(User? user) async {
    if (user == null) return;
    final docRef = ref.read(firestoreProvider).collection('users').doc(user.uid);
    final email = (user.email ?? _emailController.text.trim()).trim();
    final normalizedEmail = email.toLowerCase();
    final isUniversityVerified = _isUniversityEmail(normalizedEmail);
    final doc = await docRef.get();
    if (doc.exists) {
      final data = doc.data() ?? const <String, dynamic>{};
      final missingEmail = (data['email'] ?? '').toString().trim().isEmpty;
      final alreadyVerified = data['isUniversityVerified'] == true;
      if (missingEmail || (!alreadyVerified && isUniversityVerified)) {
        await docRef.set({
          if (missingEmail) 'email': email,
          if (!alreadyVerified && isUniversityVerified)
            'isUniversityVerified': true,
        }, SetOptions(merge: true));
      }
      return;
    }

    final fallbackName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (user.email?.split('@').first ?? 'Campus User');

    await docRef.set({
      'name': fallbackName,
      'email': email,
      'role': 'user',
      'status': 'active',
      'trustScore': 0,
      'isUniversityVerified': isUniversityVerified,
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  bool _isUniversityEmail(String email) {
    if (email.isEmpty) return false;
    return email.endsWith('@student.embuni.ac.ke') ||
        email.endsWith('@embuni.ac.ke') ||
        email.endsWith('.edu') ||
        email.contains('.ac.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                const Text('FOUNDIT-V3', style: TextStyle(letterSpacing: 2, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Text('University of Embu', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 30),
                TextFormField(
                  controller: _emailController,
                  decoration: const InputDecoration(labelText: 'Student Email', hintText: 'id@student.embuni.ac.ke'),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    if (!email.contains('@') || !email.contains('.')) return 'Enter a valid email';
                    if (!email.endsWith('@student.embuni.ac.ke')) return 'Use @student.embuni.ac.ke only';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                  validator: (value) => (value == null || value.isEmpty) ? 'Password is required' : null,
                ),
                if (_error != null) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _isLoading ? null : _submit,
                    child: _isLoading ? const CircularProgressIndicator() : const Text('Login'),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignUpPage())),
                  child: const Text("New here? Create student account"),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
