import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:find_it/app/providers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/features/legal/legal_documents.dart';

class SignUpPage extends ConsumerStatefulWidget {
  const SignUpPage({super.key});

  @override
  ConsumerState<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends ConsumerState<SignUpPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _acceptLegal = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_acceptLegal) {
      setState(() => _error = 'Please accept Terms & Conditions and Privacy Policy.');
      return;
    }
    
    setState(() { _isLoading = true; _error = null; });

    try {
      final credential = await ref.read(authRepositoryProvider).createUserWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );

      final uid = credential.user?.uid;
      if (uid == null) throw FirebaseAuthException(code: 'user-null', message: 'User creation failed');
      final email = _emailController.text.trim();
      final isUniversityVerified = _isUniversityEmail(email.toLowerCase());

      await ref.read(firestoreProvider).collection('users').doc(uid).set({
        'name': _nameController.text.trim(),
        'email': email,
        'role': 'user',
        'status': 'active',
        'trustScore': 0,
        'isUniversityVerified': isUniversityVerified,
        'legalAcceptedAt': FieldValue.serverTimestamp(),
        'legalVersion': legalLastUpdated,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) Navigator.pop(context); // Go back to login/home
    } on FirebaseAuthException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Student Registration')),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              const Icon(Icons.school, size: 64, color: Colors.blue),
              const SizedBox(height: 20),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Full Name',
                  hintText: 'Enter your name',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Name is required.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'University Email',
                  hintText: 'yourname@student.embuni.ac.ke',
                ),
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (!email.contains('@') || !email.contains('.')) {
                    return 'Enter a valid email.';
                  }
                  if (!email.endsWith('@student.embuni.ac.ke')) {
                    return 'Only University of Embu emails allowed.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passwordController,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Create Password'),
                validator: (value) => (value?.length ?? 0) < 6 ? 'Min 6 characters' : null,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: _acceptLegal,
                    onChanged: (value) => setState(() => _acceptLegal = value ?? false),
                  ),
                  Expanded(
                    child: Wrap(
                      children: [
                        const Text('I agree to the '),
                        GestureDetector(
                          onTap: () => _openLegalDialog('Terms & Conditions', termsAndConditionsText),
                          child: const Text(
                            'Terms & Conditions',
                            style: TextStyle(
                              color: Colors.blueAccent,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const Text(' and '),
                        GestureDetector(
                          onTap: () => _openLegalDialog('Privacy Policy', privacyPolicyText),
                          child: const Text(
                            'Privacy Policy',
                            style: TextStyle(
                              color: Colors.blueAccent,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const Text('.'),
                      ],
                    ),
                  ),
                ],
              ),
              if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  onPressed: _isLoading ? null : _register,
                  child: _isLoading ? const CircularProgressIndicator(color: Colors.white) : const Text('Create Account'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openLegalDialog(String title, String body) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(child: SelectableText(body)),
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

  bool _isUniversityEmail(String email) {
    if (email.isEmpty) return false;
    return email.endsWith('@student.embuni.ac.ke') ||
        email.endsWith('@embuni.ac.ke') ||
        email.endsWith('.edu') ||
        email.contains('.ac.');
  }
}
