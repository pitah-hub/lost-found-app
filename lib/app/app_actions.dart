import 'dart:io';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:find_it/features/items/domain/entities/lost_found_item.dart';
import 'package:find_it/features/matching/data/services/smart_match_service.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

class AppActions {
  static const _defaultCloudinaryCloudName = 'dauleyvec';
  static const _defaultCloudinaryUploadPreset = 'mobile_unsigned';
  static const _cloudinaryCloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
    defaultValue: _defaultCloudinaryCloudName,
  );
  static const _cloudinaryUploadPreset = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
    defaultValue: _defaultCloudinaryUploadPreset,
  );
  static const _cloudinaryFolder = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_FOLDER',
  );

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final SmartMatchService _smartMatchService;

  AppActions(this._firestore, this._auth)
    : _smartMatchService = SmartMatchService(
        firestore: _firestore,
        auth: _auth,
      );

  Future<String> initiateClaim({
    required String itemId,
    required String finderId,
    required String claimAnswer,
  }) async {
    final currentUserId = _auth.currentUser?.uid;
    if (currentUserId == null) throw Exception('Login required');
    if (finderId.isEmpty) throw Exception('Finder is missing for this item');
    if (finderId == currentUserId) {
      throw Exception('You cannot claim your own item');
    }

    final normalizedItemId = itemId.trim();
    final normalizedAnswer = claimAnswer.trim();
    if (normalizedItemId.isEmpty) throw Exception('Item id is required');
    if (normalizedAnswer.isEmpty) {
      throw Exception('Please answer the claim question');
    }

    final itemRef = _firestore.collection('items').doc(normalizedItemId);
    final userRef = _firestore.collection('users').doc(currentUserId);
    final itemSnap = await itemRef.get();
    final userSnap = await userRef.get();

    if (!userSnap.exists) throw Exception('User profile not found');
    if (!itemSnap.exists) throw Exception('Item not found');

    final userData = userSnap.data() ?? const <String, dynamic>{};
    final accountStatus = _s(userData['status']).toLowerCase();
    if (accountStatus.isNotEmpty && accountStatus != 'active') {
      throw Exception('Account is not active');
    }

    final itemData = itemSnap.data() ?? const <String, dynamic>{};
    final resolvedFinderId = _itemOwnerId(itemData, fallback: finderId);
    if (resolvedFinderId.isEmpty) {
      throw Exception('Finder is missing for this item');
    }
    if (resolvedFinderId == currentUserId) {
      throw Exception('You cannot claim your own item');
    }

    final type = _s(itemData['type']).toLowerCase();
    final status = _s(itemData['status']).toLowerCase();
    if (type != 'found') throw Exception('Only found items can be claimed');
    if (!(status == 'open' || status == 'available' || status == 'matched')) {
      throw Exception('Item not available');
    }

    final existingClaimSnap = await _firestore
        .collection('claims')
        .where('itemId', isEqualTo: normalizedItemId)
        .where('claimantId', isEqualTo: currentUserId)
        .limit(1)
        .get();

    final existingDoc = existingClaimSnap.docs.isEmpty
        ? null
        : existingClaimSnap.docs.first;
    final existingData = existingDoc?.data() ?? const <String, dynamic>{};
    final existingStatus = _s(existingData['status']).toLowerCase();
    final attempts = _toInt(existingData['attempts']);

    if (attempts >= 2) throw Exception('Max attempts reached for this item');
    if (existingStatus == 'pending') {
      throw Exception('A claim for this item is already pending');
    }
    if (existingStatus == 'approved' ||
        existingStatus == 'accepted' ||
        existingStatus == 'completed' ||
        existingStatus == 'recovered') {
      throw Exception('This claim has already been processed');
    }

    final claimRef =
        existingDoc?.reference ?? _firestore.collection('claims').doc();
    final reviewRef = claimRef.collection('private').doc('review');

    await _firestore.runTransaction((tx) async {
      tx.set(claimRef, {
        'claimId': claimRef.id,
        'itemId': normalizedItemId,
        'claimantId': currentUserId,
        'finderId': resolvedFinderId,
        'ownerId': resolvedFinderId,
        'answerCount': 1,
        'status': 'pending',
        'attempts': attempts,
        'rejectionReason': null,
        'createdAt': existingDoc == null
            ? FieldValue.serverTimestamp()
            : existingData['createdAt'] ?? FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'reviewedAt': null,
        'reviewedBy': null,
        'chatId': null,
      }, SetOptions(merge: true));
      tx.set(reviewRef, {
        'claimantId': currentUserId,
        'finderId': resolvedFinderId,
        'ownerId': resolvedFinderId,
        'answers': <String>[normalizedAnswer],
        'answerCount': 1,
        if (existingDoc == null) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });

    return '';
  }

  Future<void> sendChatMessage({
    required String chatId,
    required String content,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    final text = content.trim();
    if (text.isEmpty) return;

    await _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .add({
          'senderId': uid,
          'message': text,
          'timestamp': FieldValue.serverTimestamp(),
          'read': false,
          'deleted': false,
        });

    await _firestore.collection('chats').doc(chatId).update({
      'lastMessage': text,
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastMessageSenderId': uid,
    });
  }

  Future<void> markChatRead({
    required String chatId,
    required DateTime readAt,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    await _firestore
        .collection('chats')
        .doc(chatId)
        .collection('readState')
        .doc(uid)
        .set({
          'lastReadAt': Timestamp.fromDate(readAt),
        }, SetOptions(merge: true));
  }

  Future<void> setChatTyping({
    required String chatId,
    required bool typing,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    await _firestore
        .collection('chats')
        .doc(chatId)
        .collection('readState')
        .doc(uid)
        .set({
          'typing': typing,
          'typingUpdatedAt': FieldValue.serverTimestamp(),
          'lastSeenAt': FieldValue.serverTimestamp(),
          'isOnline': true,
        }, SetOptions(merge: true));
  }

  Future<void> setChatOnline({
    required String chatId,
    required bool online,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    await _firestore
        .collection('chats')
        .doc(chatId)
        .collection('readState')
        .doc(uid)
        .set({
          'isOnline': online,
          'lastSeenAt': FieldValue.serverTimestamp(),
          if (!online) 'typing': false,
        }, SetOptions(merge: true));
  }

  Future<void> deleteChatMessage({
    required String chatId,
    required String messageId,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    final ref = _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId);
    await ref.set({
      'deleted': true,
      'deletedAt': FieldValue.serverTimestamp(),
      'deletedBy': uid,
    }, SetOptions(merge: true));
  }

  Future<void> reportChatUser({
    required String chatId,
    required String reportedUserId,
    required String reason,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    await _firestore.collection('chatReports').add({
      'chatId': chatId,
      'reportedUserId': reportedUserId,
      'reportedBy': uid,
      'reason': reason.trim(),
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<String> ensureClaimChat({
    required String claimId,
    String? fallbackChatId,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    final normalizedClaimId = claimId.trim();
    if (normalizedClaimId.isEmpty) throw Exception('Claim id is missing');

    final claimSnap = await _firestore
        .collection('claims')
        .doc(normalizedClaimId)
        .get();
    if (!claimSnap.exists) throw Exception('Claim not found');

    final claim = claimSnap.data() ?? const <String, dynamic>{};
    final claimStatus = _s(claim['status']).toLowerCase();
    if (![
      'approved',
      'accepted',
      'completed',
      'finder_confirmed',
      'admin_approved',
    ].contains(claimStatus)) {
      throw Exception('Chat is not available for this claim yet');
    }

    final finderId = _s(claim['finderId']).isNotEmpty
        ? _s(claim['finderId'])
        : _s(claim['ownerId']);
    final claimantId = _s(claim['claimantId']);
    final itemId = _s(claim['itemId']);
    if (finderId.isEmpty || claimantId.isEmpty || itemId.isEmpty) {
      throw Exception('Claim data is incomplete');
    }
    if (uid != finderId && uid != claimantId) {
      throw Exception('You do not have access to this chat');
    }

    final canonicalChatId = _deriveClaimChatId(
      itemId: itemId,
      finderId: finderId,
      claimantId: claimantId,
    );
    final storedChatId = _s(claim['chatId']);
    final fallback = _s(fallbackChatId);
    final preferredChatId = !_isBrokenChatId(storedChatId)
        ? storedChatId
        : (!_isBrokenChatId(fallback) ? fallback : canonicalChatId);

    Future<void> upsertChat(String chatId) {
      return _firestore.collection('chats').doc(chatId).set({
        'chatId': chatId,
        'claimId': normalizedClaimId,
        'itemId': itemId,
        'participants': [finderId, claimantId],
        'createdAt': FieldValue.serverTimestamp(),
        'lastMessage': 'Claim approved',
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastMessageSenderId': finderId,
      }, SetOptions(merge: true));
    }

    try {
      final chatRef = _firestore.collection('chats').doc(preferredChatId);
      final chatSnap = await chatRef.get();
      if (!chatSnap.exists) {
        await upsertChat(preferredChatId);
      } else {
        await upsertChat(preferredChatId);
      }
      return preferredChatId;
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      await upsertChat(canonicalChatId);
      return canonicalChatId;
    }
  }

  String _deriveClaimChatId({
    required String itemId,
    required String finderId,
    required String claimantId,
  }) {
    final sorted = [finderId.trim(), claimantId.trim()]..sort();
    final safeItemId = itemId.trim().isEmpty ? 'item' : itemId.trim();
    return '${safeItemId}_${sorted.join('_')}';
  }

  bool _isBrokenChatId(String value) {
    final normalized = value.trim();
    return normalized.isEmpty || normalized == '_' || normalized == '__';
  }

  Future<String> uploadVerificationImage(String localPath) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    final file = File(localPath);
    if (!await file.exists()) {
      throw Exception('Selected image file was not found.');
    }

    // Re-encode source image to JPEG so unusual gallery formats upload reliably.
    final originalBytes = await file.readAsBytes();
    final decoded = img.decodeImage(originalBytes);
    if (decoded == null) {
      throw Exception('Selected file is not a supported image.');
    }
    final encodedJpeg = img.encodeJpg(decoded, quality: 85);

    final cloudName = _cloudinaryCloudName.trim().isEmpty
        ? _defaultCloudinaryCloudName
        : _cloudinaryCloudName.trim();
    final configuredPreset = _cloudinaryUploadPreset.trim().isEmpty
        ? _defaultCloudinaryUploadPreset
        : _cloudinaryUploadPreset.trim();

    try {
      return await _uploadToCloudinary(
        encodedJpeg: encodedJpeg,
        cloudName: cloudName,
        uploadPreset: configuredPreset,
      );
    } catch (error) {
      final message = error.toString().toLowerCase();
      final canRetryWithFallbackPreset =
          configuredPreset != _defaultCloudinaryUploadPreset &&
          message.contains('upload preset not found');
      if (!canRetryWithFallbackPreset) rethrow;

      return _uploadToCloudinary(
        encodedJpeg: encodedJpeg,
        cloudName: cloudName,
        uploadPreset: _defaultCloudinaryUploadPreset,
      );
    }
  }

  Future<String> _uploadToCloudinary({
    required List<int> encodedJpeg,
    required String cloudName,
    required String uploadPreset,
  }) async {
    final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/$cloudName/image/upload',
    );
    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = uploadPreset;
    if (_cloudinaryFolder.isNotEmpty) {
      request.fields['folder'] = _cloudinaryFolder;
    }

    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        encodedJpeg,
        filename: 'report_${DateTime.now().millisecondsSinceEpoch}.jpg',
      ),
    );

    final response = await request.send();
    final payload = await response.stream.bytesToString();
    Map<String, dynamic> data;
    try {
      data = (jsonDecode(payload) as Map).cast<String, dynamic>();
    } catch (_) {
      throw Exception(
        'Cloudinary returned invalid response (${response.statusCode}).',
      );
    }

    if (response.statusCode < 200 || response.statusCode > 299) {
      final errorMessage =
          (data['error'] as Map?)?['message']?.toString() ?? payload;
      throw Exception(
        'Cloudinary upload failed (${response.statusCode}): $errorMessage [cloud=$cloudName preset=$uploadPreset]',
      );
    }

    final secureUrl = data['secure_url']?.toString().trim() ?? '';
    if (secureUrl.isEmpty) {
      throw Exception('Cloudinary upload succeeded but secure_url is missing.');
    }

    return secureUrl;
  }

  Future<void> reportItem({
    required ItemType type,
    required String title,
    required String category,
    required String description,
    required String publicLocationName,
    required double latitude,
    required double longitude,
    String? securityQuestion,
    List<String>? verificationQuestions,
    String? imageUrl,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');

    final doc = _firestore.collection('items').doc();
    final normalizedQuestions = (verificationQuestions ?? const <String>[])
        .map((q) => q.trim())
        .where((q) => q.isNotEmpty)
        .toList();
    if (type == ItemType.found &&
        normalizedQuestions.isNotEmpty &&
        normalizedQuestions.length < 2) {
      throw Exception('At least 2 claim questions are required.');
    }
    final normalizedCategory = _smartMatchService.normalizeCategory(category);
    final locationMeta = _smartMatchService.locationMetaFromLabel(
      publicLocationName,
    );

    final newItemData = <String, dynamic>{
      'itemId': doc.id,
      'title': title.trim().isEmpty ? category.trim() : title.trim(),
      'category': category,
      'categoryKey': normalizedCategory,
      'description': description,
      'type': type.name,
      'status': type == ItemType.found ? 'available' : 'open',
      'reporterId': uid,
      'publicLocationName': publicLocationName,
      'locationLabel': publicLocationName,
      'locationZoneId': locationMeta['zoneId'],
      'locationBuildingId': locationMeta['buildingId'],
      'lat': latitude,
      'lng': longitude,
      'securityQuestion': securityQuestion,
      'verificationQuestions': normalizedQuestions,
      'imageUrl': imageUrl,
      'createdAt': FieldValue.serverTimestamp(),
    };

    final batch = _firestore.batch();
    batch.set(doc, newItemData, SetOptions(merge: true));

    final locationPrivateRef = doc.collection('private').doc('location');
    batch.set(locationPrivateRef, {
      'ownerId': uid,
      'latitude': latitude,
      'longitude': longitude,
    }, SetOptions(merge: true));

    await batch.commit();

    if (_smartMatchService.isEnabled) {
      try {
        await _smartMatchService.runMatchingForItem(
          itemId: doc.id,
          itemData: {...newItemData, 'createdAt': DateTime.now()},
          currentUserId: uid,
        );
      } catch (_) {
        // Matching is best-effort; reporting should still succeed.
      }
    }
  }

  Future<void> markItemRecovered(String itemId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');
    if (itemId.trim().isEmpty) throw Exception('Item id is missing');

    await _firestore.collection('items').doc(itemId).update({
      'status': 'resolved',
      'resolvedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> softDeleteItem(String itemId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');
    if (itemId.trim().isEmpty) throw Exception('Item id is missing');

    await _firestore.collection('items').doc(itemId).update({
      'status': 'deleted',
    });
  }

  Future<void> updateItemSecurityQuestion({
    required String itemId,
    required String securityQuestion,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('Login required');
    if (itemId.trim().isEmpty) throw Exception('Item id is missing');

    await _firestore.collection('items').doc(itemId).update({
      'securityQuestion': securityQuestion.trim(),
      'verificationQuestions': [securityQuestion.trim()],
    });
  }

  int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(_s(value)) ?? 0;
  }

  String _itemOwnerId(Map<String, dynamic> item, {String fallback = ''}) {
    final reporter = _s(item['reporterId']);
    if (reporter.isNotEmpty) return reporter;
    final userId = _s(item['userId']);
    if (userId.isNotEmpty) return userId;
    return fallback;
  }

  String _s(dynamic value) => (value ?? '').toString().trim();
}
