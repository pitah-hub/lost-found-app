import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:find_it/app/providers.dart';
import 'package:find_it/features/presentation/pages/chat_page.dart';

class ClaimItemDialog extends ConsumerStatefulWidget {
  final Map<String, dynamic> item;
  const ClaimItemDialog({super.key, required this.item});

  @override
  ConsumerState<ClaimItemDialog> createState() => _ClaimItemDialogState();
}

class _ClaimItemDialogState extends ConsumerState<ClaimItemDialog> {
  late final List<String> _questions;
  late final List<TextEditingController> _answerControllers;
  static const List<String> _safeZones = <String>[
    'Security Desk',
    'Library Entrance',
    'Main Admin Block',
    'Student Center',
  ];
  String _selectedSafeZone = _safeZones.first;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _questions = _extractQuestions(widget.item);
    _answerControllers = List<TextEditingController>.generate(
      _questions.length,
      (_) => TextEditingController(),
    );
  }

  @override
  void dispose() {
    for (final controller in _answerControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() async {
    final answers = _answerControllers
        .map((controller) => controller.text.trim())
        .toList();
    if (answers.isEmpty || answers.any((answer) => answer.isEmpty)) return;
    setState(() => _loading = true);
    try {
      final result = await ref
          .read(claimUseCaseProvider)
          .execute(
            itemId: (widget.item['id'] ?? '').toString(),
            answers: answers,
          );
      if (!result.ok) {
        throw Exception(result.message);
      }
      if (!mounted) return;
      Navigator.pop(context);

      final chatId = (result.chatId ?? '').trim();
      if (_canOpenChat(result.status, chatId)) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ChatPage(chatId: chatId)),
        );
        try {
          await ref
              .read(appActionsProvider)
              .sendChatMessage(
                chatId: chatId,
                content: 'Preferred safe meetup zone: $_selectedSafeZone',
              );
        } catch (_) {
          // Non-blocking helper message.
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.message.isEmpty
                  ? 'Claim submitted. The finder will review it shortly.'
                  : result.message,
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_friendlyError(e))));
    }
  }

  String _friendlyError(Object error) {
    final raw = error.toString().trim();
    if (raw.isEmpty) return 'Claim request failed.';
    final firstLine = raw.split('\n').first.trim();
    if (firstLine.startsWith('Exception:')) {
      return firstLine.replaceFirst('Exception:', '').trim();
    }
    if (firstLine.startsWith('Error:')) {
      return firstLine.replaceFirst('Error:', '').trim();
    }
    return firstLine;
  }

  bool _canOpenChat(String? status, String chatId) {
    if (chatId.isEmpty) return false;
    final normalizedStatus = (status ?? '').trim().toLowerCase();
    return normalizedStatus == 'approved' || normalizedStatus == 'completed';
  }

  @override
  Widget build(BuildContext context) {
    final infoColor = Theme.of(context).brightness == Brightness.dark
        ? Colors.white70
        : Colors.black54;
    return AlertDialog(
      title: const Text('Claim Request'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Answer the finder's claim review questions."),
          const SizedBox(height: 12),
          for (var i = 0; i < _questions.length; i += 1) ...[
            Text(
              'Q${i + 1}: ${_questions[i]}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _answerControllers[i],
              decoration: InputDecoration(
                hintText: 'Answer question ${i + 1}...',
              ),
            ),
            if (i < _questions.length - 1) const SizedBox(height: 10),
          ],
          const SizedBox(height: 12),
          const Text(
            'Choose a secure campus meetup area:',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedSafeZone,
            items: _safeZones
                .map(
                  (zone) =>
                      DropdownMenuItem<String>(value: zone, child: Text(zone)),
                )
                .toList(),
            onChanged: _loading
                ? null
                : (value) {
                    if (value != null) {
                      setState(() => _selectedSafeZone = value);
                    }
                  },
          ),
          const SizedBox(height: 8),
          Text(
            'Your answers will be reviewed manually by the finder.',
            style: TextStyle(fontSize: 12, color: infoColor),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Back'),
        ),
        FilledButton(
          onPressed: _loading ? null : _submit,
          child: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Submit Claim'),
        ),
      ],
    );
  }

  List<String> _extractQuestions(Map<String, dynamic> item) {
    final raw = item['verificationQuestions'];
    final fromList = raw is List
        ? raw
              .map((value) => (value ?? '').toString().trim())
              .where((value) => value.isNotEmpty)
              .toList()
        : <String>[];
    if (fromList.isNotEmpty) return fromList;

    // Hide legacy public question; fall back to generic prompts.
    return const <String>[
      'Describe a unique detail only the owner knows.',
      'Describe another hidden detail about the item.',
    ];
  }
}
