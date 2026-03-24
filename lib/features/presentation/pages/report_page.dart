import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:find_it/app/providers.dart';
import 'package:find_it/features/items/domain/entities/lost_found_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReportPage extends ConsumerStatefulWidget {
  const ReportPage({super.key, this.initialType = ItemType.lost});

  final ItemType initialType;

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends ConsumerState<ReportPage> {
  static const _categories = <String>[
    'Electronics',
    'IDs & Wallets',
    'Keys',
    'Bags',
    'Clothes',
    'Other',
  ];

  static const _draftStoragePrefix = 'report_draft_v1';
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();
  final _verificationQuestion1Controller = TextEditingController();
  final _verificationQuestion2Controller = TextEditingController();
  final _latitudeController = TextEditingController(text: '-0.506000');
  final _longitudeController = TextEditingController(text: '37.456000');
  final _picker = ImagePicker();

  late ItemType _type;
  String _category = _categories.first;
  String? _selectedImagePath;
  bool _saving = false;
  bool _fetchingLocation = false;
  Timer? _draftDebounce;
  bool _restoringDraft = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _titleController.addListener(_onDraftChanged);
    _descriptionController.addListener(_onDraftChanged);
    _locationController.addListener(_onDraftChanged);
    _verificationQuestion1Controller.addListener(_onDraftChanged);
    _verificationQuestion2Controller.addListener(_onDraftChanged);
    _latitudeController.addListener(_onDraftChanged);
    _longitudeController.addListener(_onDraftChanged);

    unawaited(_restoreDraft());
    unawaited(_recoverLostImageData());
  }

  @override
  void dispose() {
    _titleController.removeListener(_onDraftChanged);
    _descriptionController.removeListener(_onDraftChanged);
    _locationController.removeListener(_onDraftChanged);
    _verificationQuestion1Controller.removeListener(_onDraftChanged);
    _verificationQuestion2Controller.removeListener(_onDraftChanged);
    _latitudeController.removeListener(_onDraftChanged);
    _longitudeController.removeListener(_onDraftChanged);
    _draftDebounce?.cancel();
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    _verificationQuestion1Controller.dispose();
    _verificationQuestion2Controller.dispose();
    _latitudeController.dispose();
    _longitudeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = _type == ItemType.lost
        ? const Color(0xFFFF6B6B)
        : const Color(0xFF4361EE);

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121212),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Create a Report',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF121212), Color(0xFF151A24), Color(0xFF111827)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _TypeToggle(
                        type: _type,
                        onChanged: (next) {
                          setState(() => _type = next);
                          _queueDraftSave();
                        },
                      ),
                      const SizedBox(height: 14),
                      GestureDetector(
                        onTap: _pickImage,
                        child: Container(
                          height: 188,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: const Color(0xFF1A2232),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.8),
                              width: 1.4,
                            ),
                            image: _selectedImagePath == null
                                ? null
                                : DecorationImage(
                                    image: FileImage(File(_selectedImagePath!)),
                                    fit: BoxFit.cover,
                                  ),
                          ),
                          child: _selectedImagePath == null
                              ? Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.add_a_photo_outlined,
                                      size: 42,
                                      color: accent,
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'Tap to take a photo or upload',
                                      style: TextStyle(
                                        color: Color(0xFFCBD6EA),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                )
                              : null,
                        ),
                      ),
                      if (_selectedImagePath != null)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () {
                              setState(() => _selectedImagePath = null);
                              _queueDraftSave();
                            },
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Color(0xFFFF8E8E),
                            ),
                            label: const Text(
                              'Remove photo',
                              style: TextStyle(color: Color(0xFFFF8E8E)),
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _titleController,
                        style: const TextStyle(color: Color(0xFFEAF1FF)),
                        decoration: const InputDecoration(
                          labelText: 'Title',
                          hintText: 'Blue Mountain Bike',
                          prefixIcon: Icon(Icons.label_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: _category,
                        dropdownColor: const Color(0xFF1A2232),
                        style: const TextStyle(color: Color(0xFFEAF1FF)),
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          prefixIcon: Icon(Icons.category_outlined),
                        ),
                        items: _categories
                            .map(
                              (category) => DropdownMenuItem<String>(
                                value: category,
                                child: Text(category),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() => _category = value);
                          _queueDraftSave();
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _locationController,
                        style: const TextStyle(color: Color(0xFFEAF1FF)),
                        decoration: const InputDecoration(
                          labelText: 'Location',
                          hintText: 'Library block, Main gate, Cafeteria...',
                          prefixIcon: Icon(Icons.place_outlined),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _fetchingLocation
                                  ? null
                                  : _useCurrentLocation,
                              icon: _fetchingLocation
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.my_location_rounded),
                              label: Text(
                                _fetchingLocation
                                    ? 'Getting location...'
                                    : 'Use current location',
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFC8D7F0),
                                side: const BorderSide(
                                  color: Color(0xFF365078),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _CoordinatePill(
                              icon: Icons.north_rounded,
                              label: 'Lat',
                              value: _latitudeController.text,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _CoordinatePill(
                              icon: Icons.east_rounded,
                              label: 'Lng',
                              value: _longitudeController.text,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _descriptionController,
                        maxLines: 4,
                        style: const TextStyle(color: Color(0xFFEAF1FF)),
                        decoration: const InputDecoration(
                          labelText: 'Additional Details',
                          hintText: 'Color, brand, marks, when and where...',
                          alignLabelWithHint: true,
                        ),
                      ),
                      if (_type == ItemType.found) ...[
                        const SizedBox(height: 10),
                        const Text(
                          'Claim Review Questions',
                          style: TextStyle(
                            color: Color(0xFFE8F1FF),
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _VerificationPairField(
                          questionController: _verificationQuestion1Controller,
                          index: 1,
                          questionHint: 'What sticker is on the back?',
                        ),
                        const SizedBox(height: 8),
                        _VerificationPairField(
                          questionController: _verificationQuestion2Controller,
                          index: 2,
                          questionHint: 'What color is the inside lining?',
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Claimants will answer these questions and you will review them manually.',
                          style: TextStyle(
                            color: Color(0xFF9FB2CF),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _saving ? null : _submit,
                      style: FilledButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: accent,
                        minimumSize: const Size(double.infinity, 54),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Publish Report',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickImage() async {
    await _saveDraftNow();
    if (!mounted) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    PermissionStatus status;
    if (source == ImageSource.camera) {
      status = await Permission.camera.request();
    } else {
      status = await Permission.photos.request();
      if (!status.isGranted && !status.isLimited) {
        // Android versions below 13 may still rely on storage permission.
        status = await Permission.storage.request();
      }
    }
    if (!status.isGranted && !status.isLimited) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${source == ImageSource.camera ? 'Camera' : 'Gallery'} permission denied.',
          ),
        ),
      );
      return;
    }

    final image = await _picker.pickImage(source: source, imageQuality: 70);
    if (image == null) return;
    setState(() => _selectedImagePath = image.path);
    _queueDraftSave();
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _fetchingLocation = true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enable location services first.')),
        );
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Location permission denied.')),
        );
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
        ),
      );

      _latitudeController.text = position.latitude.toStringAsFixed(6);
      _longitudeController.text = position.longitude.toStringAsFixed(6);
      setState(() {});
      _queueDraftSave();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not fetch location: $e')));
    } finally {
      if (mounted) setState(() => _fetchingLocation = false);
    }
  }

  Future<void> _submit() async {
    final validationError = _validate();
    if (validationError != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(validationError)));
      return;
    }

    setState(() => _saving = true);
    String? imageUrl;
    var uploadFailed = false;
    String? uploadErrorMessage;

    try {
      if (_selectedImagePath != null) {
        try {
          imageUrl = await ref
              .read(appActionsProvider)
              .uploadVerificationImage(_selectedImagePath!);
        } catch (e) {
          uploadFailed = true;
          uploadErrorMessage = e.toString();
        }
      }

      await ref
          .read(appActionsProvider)
          .reportItem(
            type: _type,
            title: _titleController.text.trim(),
            category: _category.trim(),
            description: _descriptionController.text.trim(),
            publicLocationName: _locationController.text.trim(),
            latitude:
                double.tryParse(_latitudeController.text.trim()) ?? -0.506,
            longitude:
                double.tryParse(_longitudeController.text.trim()) ?? 37.456,
            securityQuestion: _type == ItemType.found
                ? _verificationQuestion1Controller.text.trim()
                : null,
            verificationQuestions: _type == ItemType.found
                ? <String>[
                    _verificationQuestion1Controller.text.trim(),
                    _verificationQuestion2Controller.text.trim(),
                  ]
                : null,
            imageUrl: imageUrl,
          );

      if (!mounted) return;
      _resetForm();
      await _clearDraft();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            uploadFailed
                ? 'Report submitted without image. Upload failed: ${_friendlyUploadError(uploadErrorMessage)}'
                : 'Report published successfully.',
          ),
          backgroundColor: uploadFailed ? Colors.orange : Colors.green,
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to publish report: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validate() {
    if (_titleController.text.trim().isEmpty) {
      return 'Please enter the item title.';
    }
    if (_locationController.text.trim().isEmpty) {
      return 'Please enter location.';
    }
    if (_descriptionController.text.trim().isEmpty) {
      return 'Please enter additional details.';
    }
    if (_type == ItemType.found &&
        (_verificationQuestion1Controller.text.trim().isEmpty ||
            _verificationQuestion2Controller.text.trim().isEmpty)) {
      return 'Please provide 2 claim questions for the finder review flow.';
    }
    return null;
  }

  void _resetForm() {
    setState(() {
      _type = widget.initialType;
      _category = _categories.first;
      _selectedImagePath = null;
      _latitudeController.text = '-0.506000';
      _longitudeController.text = '37.456000';
    });
    _titleController.clear();
    _descriptionController.clear();
    _locationController.clear();
    _verificationQuestion1Controller.clear();
    _verificationQuestion2Controller.clear();
  }

  String get _draftStorageKey {
    final uid = ref.read(firebaseAuthProvider).currentUser?.uid ?? 'guest';
    return '$_draftStoragePrefix:$uid';
  }

  void _onDraftChanged() {
    if (_restoringDraft) return;
    _queueDraftSave();
  }

  void _queueDraftSave() {
    _draftDebounce?.cancel();
    _draftDebounce = Timer(
      const Duration(milliseconds: 250),
      () => unawaited(_saveDraftNow()),
    );
  }

  Future<void> _saveDraftNow() async {
    if (_restoringDraft) return;
    final prefs = await SharedPreferences.getInstance();
    final payload = <String, dynamic>{
      'type': _type.name,
      'category': _category,
      'title': _titleController.text.trim(),
      'description': _descriptionController.text.trim(),
      'location': _locationController.text.trim(),
      'verificationQuestion1': _verificationQuestion1Controller.text.trim(),
      'verificationQuestion2': _verificationQuestion2Controller.text.trim(),
      'latitude': _latitudeController.text.trim(),
      'longitude': _longitudeController.text.trim(),
      'selectedImagePath': _selectedImagePath,
      'savedAt': DateTime.now().toIso8601String(),
    };
    await prefs.setString(_draftStorageKey, jsonEncode(payload));
  }

  Future<void> _restoreDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftStorageKey);
    if (raw == null || raw.trim().isEmpty) return;

    Map<String, dynamic> data;
    try {
      data = (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      return;
    }

    final savedAt = DateTime.tryParse((data['savedAt'] ?? '').toString());
    if (savedAt != null &&
        DateTime.now().difference(savedAt) > const Duration(days: 2)) {
      await _clearDraft();
      return;
    }

    _restoringDraft = true;
    try {
      final typeRaw = (data['type'] ?? '').toString().trim().toLowerCase();
      final restoredType = typeRaw == 'found' ? ItemType.found : ItemType.lost;
      final restoredCategory = (data['category'] ?? '').toString().trim();
      final restoredImagePath = (data['selectedImagePath'] ?? '').toString().trim();

      if (!mounted) return;
      setState(() {
        _type = restoredType;
        if (restoredCategory.isNotEmpty && _categories.contains(restoredCategory)) {
          _category = restoredCategory;
        }
        _selectedImagePath = restoredImagePath.isEmpty ? null : restoredImagePath;
      });
      _titleController.text = (data['title'] ?? '').toString();
      _descriptionController.text = (data['description'] ?? '').toString();
      _locationController.text = (data['location'] ?? '').toString();
      _verificationQuestion1Controller.text =
          (data['verificationQuestion1'] ?? '').toString();
      _verificationQuestion2Controller.text =
          (data['verificationQuestion2'] ?? '').toString();
      _latitudeController.text =
          (data['latitude'] ?? '').toString().trim().isEmpty ? '-0.506000' : (data['latitude'] ?? '').toString();
      _longitudeController.text =
          (data['longitude'] ?? '').toString().trim().isEmpty ? '37.456000' : (data['longitude'] ?? '').toString();
    } finally {
      _restoringDraft = false;
    }
  }

  Future<void> _clearDraft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_draftStorageKey);
  }

  Future<void> _recoverLostImageData() async {
    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty) return;

      XFile? file;
      if (response.files != null && response.files!.isNotEmpty) {
        file = response.files!.first;
      } else {
        file = response.file;
      }

      if (file == null) return;
      if (!mounted) return;
      setState(() => _selectedImagePath = file!.path);
      _queueDraftSave();
    } catch (_) {
      // Best-effort recovery. Ignore when plugin has no lost data.
    }
  }

  String _friendlyUploadError(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return 'Unknown error';
    if (text.length <= 120) return text;
    return '${text.substring(0, 117)}...';
  }
}

class _TypeToggle extends StatelessWidget {
  const _TypeToggle({required this.type, required this.onChanged});

  final ItemType type;
  final ValueChanged<ItemType> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget segment({
      required ItemType value,
      required IconData icon,
      required String label,
      required Color color,
    }) {
      final selected = type == value;
      return Expanded(
        child: InkWell(
          onTap: () => onChanged(value),
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: selected ? color : Colors.transparent,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? Colors.white : const Color(0xFFACBCD3),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : const Color(0xFFACBCD3),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: const Color(0xFF1A2232),
        border: Border.all(color: const Color(0xFF2D3D56)),
      ),
      child: Row(
        children: [
          segment(
            value: ItemType.lost,
            icon: Icons.flag_rounded,
            label: 'I Lost Something',
            color: const Color(0xFFFF6B6B),
          ),
          segment(
            value: ItemType.found,
            icon: Icons.inventory_2_rounded,
            label: 'I Found Something',
            color: const Color(0xFF4361EE),
          ),
        ],
      ),
    );
  }
}

class _VerificationPairField extends StatelessWidget {
  const _VerificationPairField({
    required this.questionController,
    required this.index,
    required this.questionHint,
  });

  final TextEditingController questionController;
  final int index;
  final String questionHint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF171F2D),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF30415A)),
      ),
      child: Column(
        children: [
          TextField(
            controller: questionController,
            maxLines: 2,
            style: const TextStyle(color: Color(0xFFEAF1FF)),
            decoration: InputDecoration(
              labelText: 'Question $index',
              hintText: questionHint,
              alignLabelWithHint: true,
              prefixIcon: const Icon(Icons.help_outline_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

class _CoordinatePill extends StatelessWidget {
  const _CoordinatePill({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2232),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF30415A)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: const Color(0xFFA7BAD5)),
          const SizedBox(width: 6),
          Text(
            '$label $value',
            style: const TextStyle(
              color: Color(0xFFD7E2F5),
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
