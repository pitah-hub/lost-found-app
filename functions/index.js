const functions = require("firebase-functions");
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");

initializeApp();
const db = getFirestore();
const { HttpsError } = functions.https;

function onCallV1(handler) {
  return functions.https.onCall(async (data, context) =>
    handler({
      data,
      auth: context.auth || null,
    })
  );
}

function onDocumentCreatedV1(path, handler) {
  return functions.firestore.document(path).onCreate(async (snap, context) =>
    handler({
      data: snap,
      params: context.params || {},
    })
  );
}

function onDocumentUpdatedV1(path, handler) {
  return functions.firestore.document(path).onUpdate(async (change, context) =>
    handler({
      data: {
        before: change.before,
        after: change.after,
      },
      params: context.params || {},
    })
  );
}

const TRUST_POINT_RULES = {
  report_found: 5,
  successful_return: 10,
  false_claim: -5,
};
const CLAIMS_24H_THRESHOLD = 5;
const REJECTED_CLAIMS_THRESHOLD = 3;
const MAX_PENDING_CLAIMS_PER_USER = 4;
const CLAIM_LOCK_ATTEMPTS = 2;
const VERIFICATION_ACCEPT_THRESHOLD = 0.67;
const VERIFICATION_MAX_ATTEMPTS_PER_ITEM = 3;
const VERIFICATION_COOLDOWN_MINUTES = 30;
const TRUST_MODEL_VERSION = "v4.0_weighted_reputation";
const TRUST_MODEL = {
  successWeight: 0.35,
  confidenceWeight: 0.25,
  behaviorWeight: 0.25,
  maturityWeight: 0.15,
  neutralBaseline: 50,
  minScore: 0,
  maxScore: 100,
  minActivityActions: 3,
  minConfidenceSamples: 2,
  maturityCapDays: 120,
  reportCreditWeight: 0.5,
  behavior: {
    baseline: 65,
    spamSafeClaimsPer24h: 3,
    claimPenaltyMax: 30,
    claimPenaltyRamp: 3,
    rejectionPenaltyMax: 40,
    rejectionPenaltyRamp: 4,
    reportBonusMax: 15,
    reportBonusRamp: 5,
    suspiciousPenalty: 25,
  },
};
const TRUST_TIER_BANDS = {
  riskyMax: 29,
  neutralMax: 59,
  trustedMax: 79,
};
const PENALTY_REJECTION_REASONS = new Set([
  "fraud_confirmed",
  "abuse_confirmed",
  "policy_violation",
  "malicious_claim",
  "sybil_detected",
  "admin_penalty",
]);
const MATCH_MODEL_VERSION = "match_v3_zone_weighted";
const MATCH_WINDOW_DAYS = 30;
const MATCH_MAX_RADIUS_METERS = 5000;
const MATCH_MIN_CANDIDATE_SCORE = 0.50;
const MATCH_NOTIFY_THRESHOLD = 0.75;
const MATCH_QUERY_LIMIT = 220;
const MATCH_WEIGHTS = {
  text: 0.40,
  location: 0.25,
  time: 0.20,
  image: 0.15,
};

function toNumber(value, fallback = 0) {
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function clamp(value, min, max) {
  return Math.max(min, Math.min(max, value));
}

function toDate(value) {
  if (!value) return null;
  if (value?.toDate && typeof value.toDate === "function") return value.toDate();
  if (value instanceof Date) return value;
  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

function isUniversityEmail(email) {
  const normalized = (email || "").toString().trim().toLowerCase();
  return normalized.endsWith(".edu") || normalized.includes(".ac.");
}

function resolveOwnerId(itemData = {}) {
  return (itemData.reporterId || itemData.ownerId || itemData.userId || "").toString().trim();
}

function normalizeAnswerText(value) {
  return (value || "")
    .toString()
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9\s]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function tokenSet(value) {
  return new Set(
    normalizeAnswerText(value)
      .split(" ")
      .map((s) => s.trim())
      .filter((s) => s.length > 1)
  );
}

function jaccardSimilarity(a, b) {
  const aSet = tokenSet(a);
  const bSet = tokenSet(b);
  if (!aSet.size || !bSet.size) return 0;
  let overlap = 0;
  for (const token of aSet) {
    if (bSet.has(token)) overlap += 1;
  }
  const union = aSet.size + bSet.size - overlap;
  return union <= 0 ? 0 : overlap / union;
}

function difficultyWeightFromValue(value) {
  const normalized = normalizeAnswerText(value);
  if (!normalized) return null;
  if (["high", "hard", "hidden", "critical", "private"].includes(normalized)) return 3;
  if (["medium", "moderate"].includes(normalized)) return 2;
  if (["low", "easy", "basic"].includes(normalized)) return 1;
  return null;
}

function inferQuestionWeight(prompt) {
  const normalized = normalizeAnswerText(prompt);
  if (!normalized) return 1;
  if (
    /(serial|engraved|engraving|initial|hidden|inside|lining|compartment|battery|unique|scratch|dent|damage|private mark|underneath|secret)/.test(normalized)
  ) {
    return 3;
  }
  if (/(sticker|logo|brand|model|keychain|zipper|pattern|case|cover|charger|lock screen)/.test(normalized)) {
    return 2;
  }
  return 1;
}

function normalizeQuestionEntry(question, index) {
  if (question && typeof question === "object" && !Array.isArray(question)) {
    const prompt = (question.question || question.prompt || question.label || `Question ${index + 1}`)
      .toString()
      .trim();
    const explicitWeight = toNumber(question.weight, Number.NaN);
    const difficultyWeight = difficultyWeightFromValue(question.difficulty);
    const weight = Number.isFinite(explicitWeight)
      ? clamp(explicitWeight, 1, 3)
      : (difficultyWeight || inferQuestionWeight(prompt));
    const expectedAnswers = [];
    if (Array.isArray(question.expectedAnswers)) {
      expectedAnswers.push(...question.expectedAnswers);
    }
    if (question.expectedAnswer != null) {
      expectedAnswers.push(question.expectedAnswer);
    }
    if (Array.isArray(question.answerKeywords)) {
      expectedAnswers.push(...question.answerKeywords);
    }
    if (Array.isArray(question.keywords)) {
      expectedAnswers.push(...question.keywords);
    }
    return {
      prompt,
      weight,
      expectedAnswers: expectedAnswers
        .map((value) => normalizeAnswerText(value))
        .filter((value) => value.length > 0),
    };
  }

  const prompt = (question || `Question ${index + 1}`).toString().trim();
  return {
    prompt,
    weight: inferQuestionWeight(prompt),
    expectedAnswers: [],
  };
}

function answerRichnessScore(answer) {
  const normalized = normalizeAnswerText(answer);
  if (!normalized) return 0;
  const tokens = Array.from(tokenSet(answer));
  const tokenScore = clamp(tokens.length / 4, 0, 1);
  const lengthScore = clamp(normalized.length / 18, 0, 1);
  return clamp((0.55 * tokenScore) + (0.45 * lengthScore), 0, 1);
}

function softMatchScore(answer, expectedAnswer) {
  const normalizedAnswer = normalizeAnswerText(answer);
  const normalizedExpected = normalizeAnswerText(expectedAnswer);
  if (!normalizedAnswer || !normalizedExpected) return 0;
  if (normalizedAnswer === normalizedExpected) return 1;
  if (
    normalizedAnswer.includes(normalizedExpected) ||
    normalizedExpected.includes(normalizedAnswer) ||
    jaccardSimilarity(normalizedAnswer, normalizedExpected) >= 0.34
  ) {
    return 0.5;
  }
  const answerTokens = tokenSet(normalizedAnswer);
  const expectedTokens = tokenSet(normalizedExpected);
  for (const token of answerTokens) {
    if (expectedTokens.has(token)) return 0.5;
  }
  return 0;
}

function computeClaimConfidenceScore({
  answers,
  questions,
  outcomeStatus,
  attempts,
}) {
  const normalizedAnswers = Array.isArray(answers)
    ? answers.map((value) => normalizeAnswerText(value)).filter((value) => value.length > 0)
    : [];
  const normalizedQuestions = Array.isArray(questions) && questions.length > 0
    ? questions.map((question, index) => normalizeQuestionEntry(question, index))
    : normalizedAnswers.map((_, index) => normalizeQuestionEntry(`Question ${index + 1}`, index));

  const approvedStatuses = new Set(["approved", "accepted", "completed", "admin_approved", "finder_confirmed"]);
  const approved = approvedStatuses.has((outcomeStatus || "").toString().trim().toLowerCase());
  const attemptPenalty = clamp(Math.max(0, toNumber(attempts, 0) - 1) * 0.06, 0, 0.18);
  const totalWeight = normalizedQuestions.reduce((sum, question) => sum + question.weight, 0);

  let weightedMatches = 0;
  let usedStructuredMatching = false;
  normalizedQuestions.forEach((question, index) => {
    const answer = normalizedAnswers[index] || "";
    if (!answer) return;
    if (question.expectedAnswers.length > 0) {
      usedStructuredMatching = true;
      let best = 0;
      for (const expectedAnswer of question.expectedAnswers) {
        best = Math.max(best, softMatchScore(answer, expectedAnswer));
      }
      weightedMatches += question.weight * best;
    }
  });

  if (usedStructuredMatching && totalWeight > 0) {
    return {
      score: clamp((weightedMatches / totalWeight) - attemptPenalty, 0, 1),
      mode: "weighted_soft_match",
      usedStructuredMatching: true,
      questionCount: normalizedQuestions.length,
    };
  }

  const avgRichness = normalizedAnswers.length === 0
    ? 0
    : normalizedAnswers.reduce((sum, answer) => sum + answerRichnessScore(answer), 0) / normalizedAnswers.length;
  const fallbackBase = approved ? 0.78 : 0.22;
  const fallbackScore = clamp((0.8 * fallbackBase) + (0.2 * avgRichness) - attemptPenalty, 0, 1);
  return {
    score: fallbackScore,
    mode: "manual_review_fallback",
    usedStructuredMatching: false,
    questionCount: normalizedQuestions.length,
  };
}

function normalizeCategoryValue(value) {
  const raw = (value || "").toString().trim().toLowerCase();
  if (!raw) return "";
  if (raw.includes("electronic") || raw.includes("phone") || raw.includes("laptop") || raw.includes("usb")) {
    return "electronics";
  }
  if (raw.includes("wallet") || raw.includes("id")) return "ids_wallets";
  if (raw.includes("key")) return "keys";
  if (raw.includes("bag") || raw.includes("backpack")) return "bags";
  return raw;
}

function textTokens(value) {
  return new Set(
    (value || "")
      .toString()
      .toLowerCase()
      .replace(/[^a-z0-9\s]/g, " ")
      .replace(/\s+/g, " ")
      .trim()
      .split(" ")
      .map((token) => token.trim())
      .filter((token) => token.length > 1)
  );
}

function setJaccard(a, b) {
  if (!a.size || !b.size) return 0;
  let overlap = 0;
  for (const token of a) {
    if (b.has(token)) overlap += 1;
  }
  const union = a.size + b.size - overlap;
  if (union <= 0) return 0;
  return clamp(overlap / union, 0, 1);
}

function textSimilarity(source = {}, candidate = {}) {
  const sourceText = `${(source.title || "").toString()} ${(source.description || "").toString()}`;
  const candidateText = `${(candidate.title || "").toString()} ${(candidate.description || "").toString()}`;
  const sourceSet = textTokens(sourceText);
  const candidateSet = textTokens(candidateText);
  return setJaccard(sourceSet, candidateSet);
}

function extractImageLabelSet(item = {}) {
  const raw = item.imageLabels || item.mlLabels || item.labels || item.aiLabels || [];
  if (!Array.isArray(raw)) return new Set();
  const labels = raw
    .map((label) => (label || "").toString().toLowerCase().trim())
    .filter((label) => label.length > 1);
  return new Set(labels);
}

function imageLabelSimilarity(source = {}, candidate = {}) {
  const a = extractImageLabelSet(source);
  const b = extractImageLabelSet(candidate);
  if (!a.size || !b.size) return 0;
  return setJaccard(a, b);
}

function toCoord(item = {}, keyA, keyB) {
  const a = toNumber(item[keyA], Number.NaN);
  if (Number.isFinite(a)) return a;
  const b = toNumber(item[keyB], Number.NaN);
  return Number.isFinite(b) ? b : null;
}

function distanceMeters(lat1, lng1, lat2, lng2) {
  const earthRadius = 6371000;
  const toRad = (deg) => deg * (Math.PI / 180);
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const p1 = toRad(lat1);
  const p2 = toRad(lat2);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(p1) * Math.cos(p2) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return earthRadius * c;
}

function normalizeLocationValue(value) {
  return (value || "")
    .toString()
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function detectBuildingId(normalized) {
  if (!normalized) return "";
  const aliases = {
    library: ["library"],
    engineering: ["engineering", "eng block", "engineer"],
    student_union: ["student union", "student center", "union"],
    security_office: ["security office", "security desk"],
    admin_block: ["admin block", "administration", "admin office"],
    cafeteria: ["cafeteria", "canteen", "dining"],
    main_gate: ["main gate"],
    vc_square: ["vc square"],
    hostels: ["hostel", "dorm", "residence"],
  };

  for (const [id, variants] of Object.entries(aliases)) {
    if (variants.some((variant) => normalized.includes(variant))) {
      return id;
    }
  }
  return "";
}

function extractSubAreaId(normalized) {
  if (!normalized) return "";
  const patterns = [
    /\b\d+(?:st|nd|rd|th)? floor\b/,
    /\b(room|rm|block|gate|desk)\s*[a-z0-9]+\b/,
  ];
  for (const pattern of patterns) {
    const match = normalized.match(pattern);
    if (match?.[0]) return match[0];
  }
  return "";
}

function deriveZoneId(normalized) {
  if (!normalized) return "";
  return normalized
    .split(" ")
    .filter((token) => token.length > 2)
    .slice(0, 2)
    .join("_");
}

function locationText(item = {}) {
  return `${(item.publicLocationName || "").toString()} ${(item.locationLabel || "").toString()}`.trim();
}

function locationMetadata(item = {}) {
  const raw = locationText(item);
  const normalized = normalizeLocationValue(raw);
  const buildingId = (item.locationBuildingId || "").toString().trim() || detectBuildingId(normalized);
  const zoneId = (item.locationZoneId || "").toString().trim() || (buildingId || deriveZoneId(normalized));
  return {
    raw,
    exactId: normalized,
    buildingId,
    zoneId,
    subAreaId: extractSubAreaId(normalized),
  };
}

function areAdjacentBuildings(first, second) {
  if (!first || !second) return false;
  const adjacency = {
    library: new Set(["student_union", "admin_block", "security_office"]),
    engineering: new Set(["student_union", "cafeteria"]),
    student_union: new Set(["library", "engineering", "cafeteria", "admin_block", "security_office"]),
    security_office: new Set(["library", "student_union", "main_gate", "admin_block"]),
    admin_block: new Set(["library", "student_union", "security_office", "main_gate"]),
    cafeteria: new Set(["engineering", "student_union"]),
    main_gate: new Set(["security_office", "admin_block"]),
  };
  return adjacency[first]?.has(second) === true || adjacency[second]?.has(first) === true;
}

function coordinateLocationScore(source = {}, candidate = {}) {
  const sourceLat = toCoord(source, "lat", "latitude");
  const sourceLng = toCoord(source, "lng", "longitude");
  const candidateLat = toCoord(candidate, "lat", "latitude");
  const candidateLng = toCoord(candidate, "lng", "longitude");
  if (
    sourceLat == null ||
    sourceLng == null ||
    candidateLat == null ||
    candidateLng == null
  ) {
    return 0;
  }
  const meters = distanceMeters(sourceLat, sourceLng, candidateLat, candidateLng);
  if (meters <= 200) return 1.0;
  if (meters <= 500) return 0.8;
  if (meters <= 1000) return 0.5;
  if (meters <= MATCH_MAX_RADIUS_METERS) return 0.2;
  return 0;
}

function locationSimilarity(source = {}, candidate = {}) {
  const sourceMeta = locationMetadata(source);
  const candidateMeta = locationMetadata(candidate);

  if (sourceMeta.exactId && sourceMeta.exactId === candidateMeta.exactId) {
    return 1.0;
  }

  if (sourceMeta.buildingId && candidateMeta.buildingId) {
    if (
      sourceMeta.buildingId === candidateMeta.buildingId &&
      sourceMeta.subAreaId &&
      sourceMeta.subAreaId === candidateMeta.subAreaId
    ) {
      return 1.0;
    }
    if (sourceMeta.buildingId === candidateMeta.buildingId) return 0.8;
    if (areAdjacentBuildings(sourceMeta.buildingId, candidateMeta.buildingId)) return 0.5;
    return 0.2;
  }

  if (sourceMeta.zoneId && sourceMeta.zoneId === candidateMeta.zoneId) return 0.8;

  const coordScore = coordinateLocationScore(source, candidate);
  if (coordScore > 0) return coordScore;

  const textOverlap = setJaccard(textTokens(sourceMeta.raw), textTokens(candidateMeta.raw));
  if (textOverlap >= 0.65) return 0.8;
  if (textOverlap >= 0.30) return 0.5;
  return 0.2;
}

function withinRadiusCandidate(source = {}, candidate = {}) {
  const sourceLat = toCoord(source, "lat", "latitude");
  const sourceLng = toCoord(source, "lng", "longitude");
  const candidateLat = toCoord(candidate, "lat", "latitude");
  const candidateLng = toCoord(candidate, "lng", "longitude");
  if (
    sourceLat == null ||
    sourceLng == null ||
    candidateLat == null ||
    candidateLng == null
  ) {
    return true;
  }
  return distanceMeters(sourceLat, sourceLng, candidateLat, candidateLng) <= MATCH_MAX_RADIUS_METERS;
}

function timeProximityScore(source = {}, candidate = {}) {
  const sourceDate = toDate(source.createdAt);
  const candidateDate = toDate(candidate.createdAt);
  if (!sourceDate || !candidateDate) return 0.35;
  const diffDays = Math.abs(sourceDate.getTime() - candidateDate.getTime()) / (1000 * 60 * 60 * 24);
  let score = Math.exp(-0.22 * diffDays);

  const sourceType = (source.type || "").toString().trim().toLowerCase();
  const candidateType = (candidate.type || "").toString().trim().toLowerCase();
  const lostDate = sourceType === "lost" ? sourceDate : (candidateType === "lost" ? candidateDate : null);
  const foundDate = sourceType === "found" ? sourceDate : (candidateType === "found" ? candidateDate : null);
  if (lostDate && foundDate && foundDate.getTime() < lostDate.getTime()) {
    const outOfOrderDays = Math.abs(lostDate.getTime() - foundDate.getTime()) / (1000 * 60 * 60 * 24);
    score *= Math.exp(-0.35 * outOfOrderDays);
  }
  return clamp(score, 0.05, 1);
}

function computeHybridMatchScore(source = {}, candidate = {}) {
  const sourceCategory = (source.categoryKey || "").toString().trim() || normalizeCategoryValue(source.category);
  const candidateCategory = (candidate.categoryKey || "").toString().trim() || normalizeCategoryValue(candidate.category);
  const sourceLocation = locationMetadata(source);
  const candidateLocation = locationMetadata(candidate);
  if (!sourceCategory || !candidateCategory || sourceCategory !== candidateCategory) {
    return {
      score: 0,
      scorePercent: 0,
      breakdown: {
        textSimilarity: 0,
        locationSimilarity: 0,
        timeCloseness: 0,
        imageSimilarity: 0,
        categoryGate: 0,
        sourceLocationZone: sourceLocation.zoneId,
        candidateLocationZone: candidateLocation.zoneId,
      },
    };
  }

  const text = textSimilarity(source, candidate);
  const image = imageLabelSimilarity(source, candidate);
  const location = locationSimilarity(source, candidate);
  const time = timeProximityScore(source, candidate);

  const raw =
    (MATCH_WEIGHTS.text * text) +
    (MATCH_WEIGHTS.location * location) +
    (MATCH_WEIGHTS.time * time) +
    (MATCH_WEIGHTS.image * image);

  const clamped = clamp(raw, 0, 1);
  return {
    score: clamped,
    scorePercent: Math.round(clamped * 100),
    breakdown: {
      textSimilarity: text,
      locationSimilarity: location,
      timeCloseness: time,
      imageSimilarity: image,
      categoryGate: 1,
      sourceLocationZone: sourceLocation.zoneId,
      candidateLocationZone: candidateLocation.zoneId,
    },
  };
}

function itemOwnerId(item = {}) {
  return (item.reporterId || item.ownerId || item.userId || "").toString().trim();
}

function pairKeyForItems(a, b) {
  const ids = [a.toString().trim(), b.toString().trim()].sort();
  return `${ids[0]}_${ids[1]}`;
}

async function evaluatePotentialMatchesForItem(itemId, itemData = {}) {
  const sourceType = (itemData.type || "").toString().trim().toLowerCase();
  if (sourceType !== "lost" && sourceType !== "found") return;
  const sourceStatus = (itemData.status || "").toString().trim().toLowerCase();
  if (!["open", "available", "matched"].includes(sourceStatus)) return;

  const sourceOwnerId = itemOwnerId(itemData);
  if (!sourceOwnerId) return;

  const sourceCategory = (itemData.categoryKey || "").toString().trim() || normalizeCategoryValue(itemData.category);
  if (!sourceCategory) return;

  const candidateType = sourceType === "found" ? "lost" : "found";
  const cutoff = new Date(Date.now() - MATCH_WINDOW_DAYS * 24 * 60 * 60 * 1000);

  const candidatesSnap = await db.collection("items")
    .where("type", "==", candidateType)
    .where("createdAt", ">=", Timestamp.fromDate(cutoff))
    .orderBy("createdAt", "desc")
    .limit(MATCH_QUERY_LIMIT)
    .get();

  const batch = db.batch();
  let writes = 0;

  for (const candidateDoc of candidatesSnap.docs) {
    if (candidateDoc.id === itemId) continue;
    const candidate = candidateDoc.data() || {};
    const candidateStatus = (candidate.status || "").toString().trim().toLowerCase();
    if (!["open", "available", "matched"].includes(candidateStatus)) continue;

    const candidateOwnerId = itemOwnerId(candidate);
    if (!candidateOwnerId || candidateOwnerId === sourceOwnerId) continue;

    const candidateCategory = (candidate.categoryKey || "").toString().trim() || normalizeCategoryValue(candidate.category);
    if (!candidateCategory || candidateCategory !== sourceCategory) continue;

    if (!withinRadiusCandidate(itemData, candidate)) continue;

    const scoring = computeHybridMatchScore(itemData, candidate);
    if (scoring.score < MATCH_MIN_CANDIDATE_SCORE) continue;

    const pairKey = pairKeyForItems(itemId, candidateDoc.id);
    const level = scoring.score >= MATCH_NOTIFY_THRESHOLD ? "strong" : "suggested";
    const shouldNotify = level === "strong";
    const sourceTitle = (itemData.title || itemData.category || "Item").toString();
    const candidateTitle = (candidate.title || candidate.category || "Item").toString();
    const matchRef = db.collection("matches").doc(pairKey);
    batch.set(matchRef, {
      matchId: pairKey,
      pairKey,
      sourceItemId: itemId,
      candidateItemId: candidateDoc.id,
      sourceItemType: sourceType,
      candidateItemType: candidateType,
      sourceTitle,
      candidateTitle,
      sourceOwnerId,
      targetOwnerId: candidateOwnerId,
      sourceCategory,
      candidateCategory,
      confidenceScore: scoring.score,
      matchScore: scoring.scorePercent,
      level,
      shouldNotify,
      createdBy: sourceOwnerId,
      scoreBreakdown: scoring.breakdown,
      algorithmVersion: MATCH_MODEL_VERSION,
      status: level,
      updatedAt: FieldValue.serverTimestamp(),
      createdAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    writes += 1;

    if (shouldNotify) {
      const commonAlert = {
        pairKey,
        sourceItemId: itemId,
        candidateItemId: candidateDoc.id,
        sourceItemType: sourceType,
        candidateItemType: candidateType,
        sourceTitle,
        candidateTitle,
        matchScore: scoring.scorePercent,
        confidenceScore: scoring.score,
        scoreBreakdown: scoring.breakdown,
        algorithmVersion: MATCH_MODEL_VERSION,
        createdBy: sourceOwnerId,
        sourceOwnerId,
        targetOwnerId: candidateOwnerId,
        status: "unread",
        alertLevel: "strong",
        updatedAt: FieldValue.serverTimestamp(),
      };

      const sourceAlertRef = db.collection("matchAlerts").doc(`${pairKey}_${sourceOwnerId}`);
      const targetAlertRef = db.collection("matchAlerts").doc(`${pairKey}_${candidateOwnerId}`);

      batch.set(sourceAlertRef, {
        ...commonAlert,
        alertId: sourceAlertRef.id,
        userId: sourceOwnerId,
        otherUserId: candidateOwnerId,
        createdAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      batch.set(targetAlertRef, {
        ...commonAlert,
        alertId: targetAlertRef.id,
        userId: candidateOwnerId,
        otherUserId: sourceOwnerId,
        createdAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      writes += 2;
    }

    if (writes >= 420) break;
  }

  if (writes > 0) {
    await batch.commit();
  }
}

function resolveTrustStats(userData = {}) {
  const stats = userData.stats || {};
  const trustSignals = userData.trustSignals || {};

  const successfulReturns = Math.max(
    0,
    Math.floor(toNumber(stats.successfulReturns, toNumber(trustSignals.successfulReturns, 0)))
  );
  const verifiedReports = Math.max(
    0,
    Math.floor(toNumber(stats.verifiedReports, toNumber(trustSignals.verifiedReports, 0)))
  );
  const penalties = Math.max(
    0,
    Math.floor(toNumber(stats.penalties, toNumber(trustSignals.confirmedPenalties, 0)))
  );
  const failedClaims = Math.max(
    0,
    Math.floor(
      toNumber(
        stats.failedClaims,
        toNumber(trustSignals.failedClaims, toNumber(userData.rejectedClaimsCount, 0))
      )
    )
  );
  const confidenceSum = Math.max(
    0,
    toNumber(stats.confidenceSum, toNumber(trustSignals.confidenceSum, 0))
  );
  const confidenceCount = Math.max(
    0,
    Math.floor(toNumber(stats.confidenceCount, toNumber(trustSignals.confidenceCount, 0)))
  );

  return {
    successfulReturns,
    verifiedReports,
    penalties,
    failedClaims,
    confidenceSum,
    confidenceCount,
  };
}

function isUniversityVerifiedProfile(userData = {}) {
  if (userData.isUniversityVerified === true) return true;
  const email = (userData.email || "").toString().trim().toLowerCase();
  return userData.emailVerified === true && isUniversityEmail(email);
}

function trustTierFromScore(score) {
  const normalized = clamp(toNumber(score, 0), TRUST_MODEL.minScore, TRUST_MODEL.maxScore);
  if (normalized <= TRUST_TIER_BANDS.riskyMax) return "risky";
  if (normalized <= TRUST_TIER_BANDS.neutralMax) return "neutral";
  if (normalized <= TRUST_TIER_BANDS.trustedMax) return "trusted";
  return "highly_trusted";
}

function blendTowardNeutral(rawScore, sampleCount, minSamples) {
  const factor = clamp(toNumber(sampleCount, 0) / Math.max(1, toNumber(minSamples, 1)), 0, 1);
  return (rawScore * factor) + (TRUST_MODEL.neutralBaseline * (1 - factor));
}

function computeSuccessComponent({
  successfulReturns,
  verifiedReports,
  penalties,
  failedClaims,
}) {
  const R = Math.max(0, toNumber(successfulReturns, 0));
  const V = Math.max(0, toNumber(verifiedReports, 0));
  const P = Math.max(0, toNumber(penalties, 0));
  const F = Math.max(0, toNumber(failedClaims, 0));
  const positiveActions = R + (V * TRUST_MODEL.reportCreditWeight);
  const evaluatedActions = positiveActions + P + F;
  const rawSuccess = evaluatedActions <= 0 ? 0.5 : positiveActions / evaluatedActions;
  return clamp(
    blendTowardNeutral(rawSuccess * 100, evaluatedActions, TRUST_MODEL.minActivityActions),
    0,
    100
  );
}

function computeAverageConfidenceComponent({ confidenceSum, confidenceCount }) {
  const sum = Math.max(0, toNumber(confidenceSum, 0));
  const count = Math.max(0, Math.floor(toNumber(confidenceCount, 0)));
  const rawAverage = count <= 0 ? TRUST_MODEL.neutralBaseline : clamp((sum / count) * 100, 0, 100);
  return clamp(
    blendTowardNeutral(rawAverage, count, TRUST_MODEL.minConfidenceSamples),
    0,
    100
  );
}

async function collectBehaviorMetricsForUser(userId) {
  const now = Date.now();
  const last24h = now - (24 * 60 * 60 * 1000);
  const last30d = now - (30 * 24 * 60 * 60 * 1000);

  const [claimSnap, reporterItemSnap, legacyItemSnap] = await Promise.all([
    db.collection("claims").where("claimantId", "==", userId).limit(200).get(),
    db.collection("items").where("reporterId", "==", userId).limit(200).get(),
    db.collection("items").where("userId", "==", userId).limit(200).get(),
  ]);

  let claimsLast24h = 0;
  let rejectionsLast30d = 0;
  claimSnap.forEach((doc) => {
    const data = doc.data() || {};
    const createdAt = toDate(data.createdAt);
    if (createdAt && createdAt.getTime() >= last24h) {
      claimsLast24h += 1;
    }

    const status = (data.status || "").toString().trim().toLowerCase();
    const reviewedAt = toDate(data.reviewedAt || data.updatedAt);
    const rejectionReason = (data.rejectionReason || "").toString().trim().toLowerCase();
    const ignoredRejection =
      rejectionReason === "item_claimed_elsewhere" ||
      rejectionReason === "auto_closed_claim_taken";
    if (status === "rejected" && !ignoredRejection && reviewedAt && reviewedAt.getTime() >= last30d) {
      rejectionsLast30d += 1;
    }
  });

  const recentReportIds = new Set();
  const countRecentReport = (snap) => {
    snap.forEach((doc) => {
      if (recentReportIds.has(doc.id)) return;
      const data = doc.data() || {};
      const createdAt = toDate(data.createdAt);
      const status = (data.status || "").toString().trim().toLowerCase();
      if (createdAt && createdAt.getTime() >= last30d && status !== "deleted") {
        recentReportIds.add(doc.id);
      }
    });
  };
  countRecentReport(reporterItemSnap.docs);
  countRecentReport(legacyItemSnap.docs);

  return {
    claimsLast24h,
    rejectionsLast30d,
    reportsLast30d: recentReportIds.size,
  };
}

function computeBehaviorComponent({
  claimsLast24h,
  rejectionsLast30d,
  reportsLast30d,
  isSuspicious,
}) {
  const extraClaims = Math.max(0, toNumber(claimsLast24h, 0) - TRUST_MODEL.behavior.spamSafeClaimsPer24h);
  const claimPenalty = clamp(
    (extraClaims / Math.max(1, TRUST_MODEL.behavior.claimPenaltyRamp)) * TRUST_MODEL.behavior.claimPenaltyMax,
    0,
    TRUST_MODEL.behavior.claimPenaltyMax
  );
  const rejectionPenalty = clamp(
    (toNumber(rejectionsLast30d, 0) / Math.max(1, TRUST_MODEL.behavior.rejectionPenaltyRamp)) *
      TRUST_MODEL.behavior.rejectionPenaltyMax,
    0,
    TRUST_MODEL.behavior.rejectionPenaltyMax
  );
  const reportBonus = clamp(
    (toNumber(reportsLast30d, 0) / Math.max(1, TRUST_MODEL.behavior.reportBonusRamp)) *
      TRUST_MODEL.behavior.reportBonusMax,
    0,
    TRUST_MODEL.behavior.reportBonusMax
  );
  const suspiciousPenalty = isSuspicious ? TRUST_MODEL.behavior.suspiciousPenalty : 0;
  return clamp(
    TRUST_MODEL.behavior.baseline + reportBonus - claimPenalty - rejectionPenalty - suspiciousPenalty,
    0,
    100
  );
}

function computeMaturityComponent(userData = {}) {
  const createdAt = toDate(userData.createdAt || userData.dateJoined);
  if (!createdAt) return 0;
  const ageDays = Math.max(0, (Date.now() - createdAt.getTime()) / (1000 * 60 * 60 * 24));
  return clamp((ageDays / TRUST_MODEL.maturityCapDays) * 100, 0, 100);
}

function trustScoreFromSignals({
  success,
  confidence,
  behavior,
  maturity,
}) {
  const raw =
    (TRUST_MODEL.successWeight * clamp(success, 0, 100)) +
    (TRUST_MODEL.confidenceWeight * clamp(confidence, 0, 100)) +
    (TRUST_MODEL.behaviorWeight * clamp(behavior, 0, 100)) +
    (TRUST_MODEL.maturityWeight * clamp(maturity, 0, 100));
  return Math.round(clamp(raw, TRUST_MODEL.minScore, TRUST_MODEL.maxScore));
}

function rejectionShouldApplyPenalty(reason) {
  const normalized = (reason || "").toString().trim().toLowerCase();
  return PENALTY_REJECTION_REASONS.has(normalized);
}

async function recomputeTrustScoreForUser(userId) {
  if (!userId) return;
  const userRef = db.collection("users").doc(userId);
  const [userSnap, behaviorMetrics] = await Promise.all([
    userRef.get(),
    collectBehaviorMetricsForUser(userId),
  ]);
  if (!userSnap.exists) return;

  const userData = userSnap.data() || {};
  const trustSignals = userData.trustSignals || {};
  const stats = resolveTrustStats(userData);
  const success = computeSuccessComponent({
    successfulReturns: stats.successfulReturns,
    verifiedReports: stats.verifiedReports,
    penalties: stats.penalties,
    failedClaims: stats.failedClaims,
  });
  const confidence = computeAverageConfidenceComponent({
    confidenceSum: stats.confidenceSum,
    confidenceCount: stats.confidenceCount,
  });
  const behavior = computeBehaviorComponent({
    claimsLast24h: behaviorMetrics.claimsLast24h,
    rejectionsLast30d: behaviorMetrics.rejectionsLast30d,
    reportsLast30d: behaviorMetrics.reportsLast30d,
    isSuspicious: userData.suspicious === true,
  });
  const maturity = computeMaturityComponent(userData);
  const score = trustScoreFromSignals({
    success,
    confidence,
    behavior,
    maturity,
  });
  const trustTier = trustTierFromScore(score);

  await userRef.set(
    {
      trustScore: score,
      trustTier,
      stats: {
        successfulReturns: stats.successfulReturns,
        verifiedReports: stats.verifiedReports,
        penalties: stats.penalties,
        failedClaims: stats.failedClaims,
        confidenceSum: stats.confidenceSum,
        confidenceCount: stats.confidenceCount,
      },
      trustSignals: {
        successfulReturns: stats.successfulReturns,
        verifiedReports: stats.verifiedReports,
        confirmedPenalties: stats.penalties,
        failedClaims: stats.failedClaims,
        confidenceSum: stats.confidenceSum,
        confidenceCount: stats.confidenceCount,
        ...(trustSignals.lastMeaningfulActionAt
          ? { lastMeaningfulActionAt: trustSignals.lastMeaningfulActionAt }
          : {}),
      },
      trustModelVersion: TRUST_MODEL_VERSION,
      trustModelMeta: {
        weights: {
          success: TRUST_MODEL.successWeight,
          confidence: TRUST_MODEL.confidenceWeight,
          behavior: TRUST_MODEL.behaviorWeight,
          maturity: TRUST_MODEL.maturityWeight,
        },
        neutralBaseline: TRUST_MODEL.neutralBaseline,
        minActivityActions: TRUST_MODEL.minActivityActions,
        minConfidenceSamples: TRUST_MODEL.minConfidenceSamples,
        maturityCapDays: TRUST_MODEL.maturityCapDays,
        tiers: TRUST_TIER_BANDS,
        components: {
          success,
          confidence,
          behavior,
          maturity,
        },
        behaviorWindows: {
          claimsLast24h: behaviorMetrics.claimsLast24h,
          rejectionsLast30d: behaviorMetrics.rejectionsLast30d,
          reportsLast30d: behaviorMetrics.reportsLast30d,
        },
        recomputedAt: FieldValue.serverTimestamp(),
      },
    },
    { merge: true }
  );
}

function assertAuthenticatedUser(request) {
  if (!request.auth) {
    throw new HttpsError("permission-denied", "Authentication required.");
  }
}

function hasAdminClaim(request) {
  return request?.auth?.token?.role === "admin" || request?.auth?.token?.admin === true;
}

async function syncRoleClaims(userId, role) {
  const auth = getAuth();
  const user = await auth.getUser(userId);
  const existingClaims = user.customClaims || {};
  const isAdmin = role === "admin";
  const nextClaims = {
    ...existingClaims,
    role: isAdmin ? "admin" : "user",
    admin: isAdmin,
  };
  await auth.setCustomUserClaims(userId, nextClaims);
}

async function writeAdminAuditLog({
  actorId,
  action,
  targetCollection,
  targetId,
  details = {},
}) {
  await db.collection("adminAuditLogs").add({
    actorId,
    action,
    targetCollection,
    targetId,
    details,
    createdAt: FieldValue.serverTimestamp(),
  });
}

function wantsEmailNotifications(userData) {
  return userData?.notificationPrefs?.email === true;
}

function truncateText(text, maxLength = 160) {
  if (!text) return "";
  if (text.length <= maxLength) return text;
  return `${text.slice(0, maxLength - 3)}...`;
}

async function queueEmail({
  to,
  subject,
  text,
  html,
}) {
  if (!to) return;
  await db.collection("mail").add({
    to,
    message: {
      subject,
      text,
      ...(html ? { html } : {}),
    },
    createdAt: FieldValue.serverTimestamp(),
    source: "found_it_app",
  });
}

async function sendEmailIfEnabled(userId, { subject, text, html }) {
  if (!userId) return;
  const userSnap = await db.collection("users").doc(userId).get();
  if (!userSnap.exists) return;
  const userData = userSnap.data() || {};
  const email = (userData.email || "").toString().trim();
  if (!email || !wantsEmailNotifications(userData)) return;
  await queueEmail({
    to: email,
    subject,
    text,
    html,
  });
}

async function assertAdmin(request) {
  assertAuthenticatedUser(request);
  if (hasAdminClaim(request)) return;

  const userDoc = await db.collection("users").doc(request.auth.uid).get();
  if (userDoc.exists && userDoc.data().role === "admin") {
    // Self-heal missing claims for existing admins.
    await syncRoleClaims(request.auth.uid, "admin");
    return;
  }

  if (!userDoc.exists || userDoc.data().role !== "admin") {
    throw new HttpsError("permission-denied", "Admin access required.");
  }
}

function dayKey(date) {
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, "0")}-${String(date.getUTCDate()).padStart(2, "0")}`;
}

async function evaluateSuspiciousForUser(userId) {
  const userRef = db.collection("users").doc(userId);
  const userSnap = await userRef.get();
  if (!userSnap.exists) return;

  const now = new Date();
  const last24h = new Date(now.getTime() - 24 * 60 * 60 * 1000);
  const claimsSnap = await db.collection("claims").where("claimantId", "==", userId).get();

  let claims24h = 0;
  let rejectedClaims = 0;
  for (const doc of claimsSnap.docs) {
    const data = doc.data();
    const createdAt = data.createdAt?.toDate?.();
    if (createdAt && createdAt >= last24h) claims24h += 1;
    if (
      data.status === "rejected" &&
      (data.rejectionReason || "") !== "item_claimed_elsewhere"
    ) {
      rejectedClaims += 1;
    }
  }

  const reasons = [];
  if (claims24h > CLAIMS_24H_THRESHOLD) reasons.push("high_claim_velocity_24h");
  if (rejectedClaims >= REJECTED_CLAIMS_THRESHOLD) reasons.push("repeated_rejected_claims");

  const userData = userSnap.data();
  const deviceId = userData.deviceId;
  if (deviceId) {
    const sameDevice = await db.collection("users").where("deviceId", "==", deviceId).get();
    if (sameDevice.size > 1) reasons.push("shared_device_id");
  }

  const suspicious = reasons.length > 0;
  await userRef.set(
    {
      suspicious,
      suspiciousReasons: reasons,
      suspiciousEvaluatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  const flaggedRef = db.collection("flaggedAccounts").doc(userId);
  if (suspicious) {
    await flaggedRef.set(
      {
        userId,
        reasons,
        claims24h,
        rejectedClaims,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  } else {
    await flaggedRef.delete().catch(() => {});
  }
}

exports.createTrustLog = onCallV1(async (request) => {
  await assertAdmin(request);

  const actionType = request.data?.actionType;
  const requestedUserId = request.data?.userId;
  if (!actionType || !(actionType in TRUST_POINT_RULES)) {
    throw new HttpsError("invalid-argument", "Invalid actionType.");
  }
  const userId = (requestedUserId || "").toString().trim();
  if (!userId) {
    throw new HttpsError("invalid-argument", "userId is required.");
  }

  const logRef = db.collection("trustLogs").doc();
  await logRef.set({
    id: logRef.id,
    userId,
    actionType,
    points: TRUST_POINT_RULES[actionType],
    createdBy: request.auth.uid,
    source: "admin_manual",
    createdAt: FieldValue.serverTimestamp(),
  });
  await writeAdminAuditLog({
    actorId: request.auth.uid,
    action: "create_trust_log",
    targetCollection: "trustLogs",
    targetId: logRef.id,
    details: { userId, actionType },
  });

  return { ok: true, logId: logRef.id };
});

exports.refreshMyRoleClaims = onCallV1(async (request) => {
  assertAuthenticatedUser(request);
  const uid = request.auth.uid;
  const userDoc = await db.collection("users").doc(uid).get();
  if (!userDoc.exists) {
    throw new HttpsError("failed-precondition", "User profile not found.");
  }

  const role = userDoc.data().role || "user";
  await syncRoleClaims(uid, role);
  return { ok: true, role };
});

exports.setItemPendingForClaim = onCallV1(async (request) => {
  assertAuthenticatedUser(request);

  const claimantId = request.auth.uid;
  const itemId = (request.data?.itemId || "").toString().trim();
  const claimId = (request.data?.claimId || "").toString().trim();
  const finderIdHint = (request.data?.finderId || "").toString().trim();

  if (!itemId) {
    throw new HttpsError("invalid-argument", "itemId is required.");
  }
  if (!claimId) {
    throw new HttpsError("invalid-argument", "claimId is required.");
  }

  const userSnap = await db.collection("users").doc(claimantId).get();
  if (!userSnap.exists) {
    throw new HttpsError("permission-denied", "User profile missing.");
  }
  const userStatus = userSnap.data().status;
  if (userStatus && userStatus !== "active") {
    throw new HttpsError("permission-denied", "Account is not active.");
  }

  const claimRef = db.collection("claims").doc(claimId);
  const itemRef = db.collection("items").doc(itemId);

  await db.runTransaction(async (tx) => {
    const claimSnap = await tx.get(claimRef);
    if (!claimSnap.exists) {
      throw new HttpsError("failed-precondition", "Claim record not found.");
    }
    const claim = claimSnap.data() || {};
    if (claim.claimantId !== claimantId) {
      throw new HttpsError("permission-denied", "Claim does not belong to this user.");
    }
    if (claim.itemId !== itemId) {
      throw new HttpsError("failed-precondition", "Claim item mismatch.");
    }
    if (claim.status !== "pending") {
      throw new HttpsError("failed-precondition", "Claim is not pending.");
    }

    const itemSnap = await tx.get(itemRef);
    if (!itemSnap.exists) {
      throw new HttpsError("not-found", "Item not found.");
    }
    const item = itemSnap.data() || {};
    const reporterId = (item.reporterId || item.userId || "").toString();
    if (!reporterId) {
      throw new HttpsError("failed-precondition", "Item owner is missing.");
    }
    if (reporterId === claimantId) {
      throw new HttpsError("permission-denied", "You cannot claim your own item.");
    }
    if (finderIdHint && finderIdHint !== reporterId) {
      throw new HttpsError("failed-precondition", "Finder does not match item owner.");
    }
    if ((claim.finderId || "").toString() !== reporterId) {
      throw new HttpsError("failed-precondition", "Claim finder does not match item owner.");
    }
    if (item.type !== "found") {
      throw new HttpsError("failed-precondition", "Only found items can be claimed.");
    }

    const status = (item.status || "").toString();
    if (status === "resolved" || status === "deleted") {
      throw new HttpsError("failed-precondition", "This item can no longer be claimed.");
    }

    if (status !== "pending") {
      tx.set(
        itemRef,
        {
          status: "pending",
          pendingClaimantId: claimantId,
          pendingClaimId: claimId,
          pendingAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }

    tx.set(
      claimRef,
      {
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });

  return { ok: true, itemId, claimId, status: "pending" };
});

async function assertUniversityVerifiedForClaims(request, userData) {
  if (hasAdminClaim(request)) return;
  const token = request.auth?.token || {};
  const email = (token.email || userData.email || "").toString().trim().toLowerCase();
  const domainVerified = isUniversityEmail(email);
  const tokenVerified = token.email_verified === true && domainVerified;
  const profileVerified = userData.isUniversityVerified === true ||
    isUniversityEmail((userData.email || "").toString().trim().toLowerCase());
  if (!domainVerified && !tokenVerified && !profileVerified) {
    throw new HttpsError(
      "permission-denied",
      "University email verification required before creating claims."
    );
  }
}

exports.createClaimRequest = onCallV1(async (request) => {
  assertAuthenticatedUser(request);
  const claimantId = request.auth.uid;
  const itemId = (request.data?.itemId || "").toString().trim();
  const answersRaw = Array.isArray(request.data?.answers) ? request.data.answers : [];
  const answers = answersRaw
    .map((value) => (value || "").toString().trim())
    .filter((value) => value.length > 0);

  if (!itemId) {
    throw new HttpsError("invalid-argument", "itemId is required.");
  }
  if (!answers.length) {
    throw new HttpsError(
      "invalid-argument",
      "Please answer all claim questions."
    );
  }

  const userRef = db.collection("users").doc(claimantId);
  const itemRef = db.collection("items").doc(itemId);
  const [userSnap, itemSnap] = await Promise.all([userRef.get(), itemRef.get()]);
  if (!userSnap.exists) {
    throw new HttpsError("permission-denied", "User profile not found.");
  }
  if (!itemSnap.exists) {
    throw new HttpsError("not-found", "Item not found.");
  }

  const userData = userSnap.data() || {};
  if (userData.status && userData.status !== "active") {
    throw new HttpsError("permission-denied", "Account is not active.");
  }

  const itemData = itemSnap.data() || {};
  const ownerId = resolveOwnerId(itemData);
  if (!ownerId) {
    throw new HttpsError("failed-precondition", "Item owner is missing.");
  }
  if (ownerId === claimantId) {
    throw new HttpsError("permission-denied", "You cannot claim your own item.");
  }
  if ((itemData.type || "").toString() !== "found") {
    throw new HttpsError("failed-precondition", "Only found items can be claimed.");
  }

  const itemStatus = (itemData.status || "").toString().trim().toLowerCase();
  if (itemStatus !== "open" && itemStatus !== "matched" && itemStatus !== "available") {
    throw new HttpsError("failed-precondition", "Item not available.");
  }

  const manualQuestionCount = Array.isArray(itemData.verificationQuestions)
    ? itemData.verificationQuestions
      .map((value) => (value || "").toString().trim())
      .filter((value) => value.length > 0)
      .length
    : 0;
  if (manualQuestionCount > 0 && answers.length < manualQuestionCount) {
    throw new HttpsError("invalid-argument", "Please answer all claim questions.");
  }

  const existingManualClaimSnap = await db
    .collection("claims")
    .where("itemId", "==", itemId)
    .where("claimantId", "==", claimantId)
    .limit(1)
    .get();

  let manualClaimRef = db.collection("claims").doc();
  let existingManualClaim = null;
  if (!existingManualClaimSnap.empty) {
    existingManualClaim = existingManualClaimSnap.docs[0].data() || {};
    manualClaimRef = existingManualClaimSnap.docs[0].ref;
  }

  const manualAttempts = Math.max(0, toNumber(existingManualClaim?.attempts, 0));
  const manualStatus = (existingManualClaim?.status || "").toString().trim().toLowerCase();
  if (manualAttempts >= CLAIM_LOCK_ATTEMPTS) {
    throw new HttpsError("resource-exhausted", "Max attempts reached for this item.");
  }
  if (manualStatus === "pending") {
    throw new HttpsError("already-exists", "A claim for this item is already pending.");
  }
  if (["approved", "accepted", "completed", "recovered"].includes(manualStatus)) {
    throw new HttpsError("failed-precondition", "This claim has already been processed.");
  }

  await db.runTransaction(async (tx) => {
    const reviewRef = manualClaimRef.collection("private").doc("review");
    tx.set(
      manualClaimRef,
      {
        claimId: manualClaimRef.id,
        itemId,
        claimantId,
        finderId: ownerId,
        ownerId,
        answerCount: answers.length,
        status: "pending",
        attempts: manualAttempts,
        rejectionReason: null,
        createdAt: existingManualClaim?.createdAt || FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        reviewedAt: null,
        reviewedBy: null,
        chatId: null,
        confidenceScore: null,
        confidenceMode: null,
        confidenceQuestionCount: null,
        trustConfidenceAppliedAt: null,
      },
      { merge: true }
    );
    tx.set(
      reviewRef,
      {
        claimantId,
        finderId: ownerId,
        ownerId,
        answers,
        answerCount: answers.length,
        ...(existingManualClaim ? {} : { createdAt: FieldValue.serverTimestamp() }),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });

  const manualItemLabel = (itemData.title || itemData.category || "your item").toString();
  try {
    await Promise.all([
      sendEmailIfEnabled(ownerId, {
        subject: "Found it: new claim awaiting review",
        text: `A new claim for \"${manualItemLabel}\" is waiting for your review.`,
      }),
      sendEmailIfEnabled(claimantId, {
        subject: "Found it: claim submitted",
        text: `Your claim for \"${manualItemLabel}\" was submitted and is pending finder review.`,
      }),
    ]);
  } catch (e) {
    console.error("Failed to queue manual claim submission emails", {
      claimId: manualClaimRef.id,
      error: e.message,
    });
  }

  return {
    ok: true,
    claimId: manualClaimRef.id,
    status: "pending",
    message: "Claim submitted. The finder has been notified to review it.",
  };
});

exports.confirmClaimReturn = onCallV1(async (request) => {
  assertAuthenticatedUser(request);
  const actorId = request.auth.uid;
  const claimId = (request.data?.claimId || "").toString().trim();
  if (!claimId) {
    throw new HttpsError("invalid-argument", "claimId is required.");
  }

  const claimRef = db.collection("claims").doc(claimId);
  let itemId = "";
  let claimantId = "";
  let finderId = "";

  await db.runTransaction(async (tx) => {
    const claimSnap = await tx.get(claimRef);
    if (!claimSnap.exists) {
      throw new HttpsError("not-found", "Claim not found.");
    }
    const claim = claimSnap.data() || {};
    const status = (claim.status || "").toString().toLowerCase();
    if (status !== "approved" && status !== "accepted") {
      throw new HttpsError(
        "failed-precondition",
        "Only approved claims can be marked recovered."
      );
    }

    itemId = (claim.itemId || "").toString().trim();
    claimantId = (claim.claimantId || "").toString().trim();
    finderId = (claim.finderId || claim.ownerId || "").toString().trim();
    if (!itemId || !claimantId || !finderId) {
      throw new HttpsError("failed-precondition", "Claim data is incomplete.");
    }
    if (finderId !== actorId) {
      throw new HttpsError("permission-denied", "Only the finder can confirm return.");
    }

    tx.set(
      claimRef,
      {
        status: "completed",
        completedAt: FieldValue.serverTimestamp(),
        completedBy: actorId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    tx.set(
      db.collection("items").doc(itemId),
      {
        status: "recovered",
        resolvedAt: FieldValue.serverTimestamp(),
        activeClaimId: claimId,
        claimedBy: claimantId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    tx.set(
      db.collection("users").doc(finderId),
      {
        stats: {
          successfulReturns: FieldValue.increment(1),
          verifiedReports: FieldValue.increment(1),
        },
        trustSignals: {
          successfulReturns: FieldValue.increment(1),
          verifiedReports: FieldValue.increment(1),
          lastMeaningfulActionAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );

    tx.set(
      db.collection("users").doc(claimantId),
      {
        stats: {
          verifiedReports: FieldValue.increment(1),
        },
        trustSignals: {
          verifiedReports: FieldValue.increment(1),
          lastMeaningfulActionAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
  });

  await Promise.all([
    recomputeTrustScoreForUser(claimantId),
    recomputeTrustScoreForUser(finderId),
  ]);

  return {
    ok: true,
    claimId,
    itemId,
    status: "completed",
    message: "Item marked as recovered.",
  };
});

exports.adminApproveClaimRecovery = onCallV1(async (request) => {
  await assertAdmin(request);
  const actorId = request.auth.uid;
  const claimId = (request.data?.claimId || "").toString().trim();
  if (!claimId) {
    throw new HttpsError("invalid-argument", "claimId is required.");
  }

  const claimRef = db.collection("claims").doc(claimId);
  let itemId = "";
  let claimantId = "";
  let finderId = "";

  await db.runTransaction(async (tx) => {
    const claimSnap = await tx.get(claimRef);
    if (!claimSnap.exists) {
      throw new HttpsError("not-found", "Claim not found.");
    }
    const claim = claimSnap.data() || {};
    const status = (claim.status || "").toString().toLowerCase();
    if (status !== "finder_confirmed") {
      throw new HttpsError(
        "failed-precondition",
        "Only finder-confirmed claims can be approved."
      );
    }

    itemId = (claim.itemId || "").toString().trim();
    claimantId = (claim.claimantId || "").toString().trim();
    finderId = (claim.finderId || claim.ownerId || "").toString().trim();
    if (!itemId || !claimantId || !finderId) {
      throw new HttpsError("failed-precondition", "Claim data is incomplete.");
    }

    const itemRef = db.collection("items").doc(itemId);
    tx.set(
      claimRef,
      {
        status: "admin_approved",
        adminApprovedAt: FieldValue.serverTimestamp(),
        adminApprovedBy: actorId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    tx.set(
      itemRef,
      {
        status: "recovered",
        resolvedAt: FieldValue.serverTimestamp(),
        activeClaimId: claimId,
        claimedBy: claimantId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });

  await Promise.all([
    recomputeTrustScoreForUser(claimantId),
    recomputeTrustScoreForUser(finderId),
  ]);

  await writeAdminAuditLog({
    actorId,
    action: "claim_admin_approved",
    targetCollection: "claims",
    targetId: claimId,
    details: {
      itemId,
      claimantId,
      finderId,
    },
  });

  return {
    ok: true,
    claimId,
    itemId,
    status: "admin_approved",
    message: "Claim approved and item marked recovered.",
  };
});

exports.acceptClaimRequest = onCallV1(async (request) => {
  assertAuthenticatedUser(request);
  const actorId = request.auth.uid;
  const claimId = (request.data?.claimId || "").toString().trim();
  if (!claimId) {
    throw new HttpsError("invalid-argument", "claimId is required.");
  }

  const claimRef = db.collection("claims").doc(claimId);
  let claimantId = "";
  let ownerId = "";
  let itemId = "";
  let chatId = "";

  await db.runTransaction(async (tx) => {
    const claimSnap = await tx.get(claimRef);
    if (!claimSnap.exists) {
      throw new HttpsError("not-found", "Claim not found.");
    }
    const claim = claimSnap.data() || {};
    if ((claim.status || "").toString().trim().toLowerCase() !== "pending") {
      throw new HttpsError("failed-precondition", "Only pending claims can be approved.");
    }

    claimantId = (claim.claimantId || "").toString().trim();
    itemId = (claim.itemId || "").toString().trim();
    if (!claimantId || !itemId) {
      throw new HttpsError("failed-precondition", "Claim data is incomplete.");
    }

    const itemRef = db.collection("items").doc(itemId);
    const itemSnap = await tx.get(itemRef);
    if (!itemSnap.exists) {
      throw new HttpsError("not-found", "Item not found.");
    }
    const item = itemSnap.data() || {};
    ownerId = resolveOwnerId(item);
    if (!ownerId) {
      throw new HttpsError("failed-precondition", "Item owner is missing.");
    }
    if (actorId !== ownerId && !hasAdminClaim(request)) {
      throw new HttpsError("permission-denied", "Only the finder can approve this claim.");
    }

    const sorted = [ownerId, claimantId].sort();
    chatId = `${itemId}_${sorted[0]}_${sorted[1]}`;

    tx.set(
      claimRef,
      {
        status: "approved",
        approvedAt: FieldValue.serverTimestamp(),
        approvedBy: actorId,
        ownerId,
        finderId: ownerId,
        chatId,
        reviewedAt: FieldValue.serverTimestamp(),
        reviewedBy: actorId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    tx.set(
      itemRef,
      {
        status: "claimed",
        activeClaimId: claimId,
        claimedBy: claimantId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    const otherPendingQuery = db.collection("claims")
      .where("itemId", "==", itemId)
      .where("status", "==", "pending");
    const otherPendingSnap = await tx.get(otherPendingQuery);
    for (const pendingDoc of otherPendingSnap.docs) {
      if (pendingDoc.id === claimId) continue;
      tx.set(
        pendingDoc.ref,
        {
          status: "rejected",
          rejectionReason: "item_claimed_elsewhere",
          reviewedAt: FieldValue.serverTimestamp(),
          reviewedBy: actorId,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }
  });

  const chatRef = db.collection("chats").doc(chatId);
  await chatRef.set({
    chatId,
    claimId,
    itemId,
    participants: [ownerId, claimantId],
    createdAt: FieldValue.serverTimestamp(),
    lastMessage: "Claim approved",
    lastMessageAt: FieldValue.serverTimestamp(),
    lastMessageSenderId: actorId,
  }, { merge: true });
  await chatRef.collection("messages").add({
    senderId: actorId,
    message: "Claim approved. You may now chat.",
    timestamp: FieldValue.serverTimestamp(),
    read: false,
    deleted: false,
    system: true,
  });

  try {
    await Promise.all([
      sendEmailIfEnabled(claimantId, {
        subject: "Found it: claim approved",
        text: "Your claim was approved. You can now coordinate in chat.",
      }),
      sendEmailIfEnabled(ownerId, {
        subject: "Found it: claim approved",
        text: "You approved a claim. Coordinate secure handover in chat.",
      }),
    ]);
  } catch (e) {
    console.error("Failed to queue claim approved emails", { claimId, error: e.message });
  }

  return {
    ok: true,
    claimId,
    itemId,
    chatId,
    status: "approved",
    message: "Claim approved. You may now chat.",
  };
});

exports.rejectClaimRequest = onCallV1(async (request) => {
  assertAuthenticatedUser(request);
  const actorId = request.auth.uid;
  const claimId = (request.data?.claimId || "").toString().trim();
  if (!claimId) {
    throw new HttpsError("invalid-argument", "claimId is required.");
  }

  const claimRef = db.collection("claims").doc(claimId);
  let attempts = 0;
  let claimantId = "";

  await db.runTransaction(async (tx) => {
    const claimSnap = await tx.get(claimRef);
    if (!claimSnap.exists) {
      throw new HttpsError("not-found", "Claim not found.");
    }
    const claim = claimSnap.data() || {};
    const finderId = (claim.finderId || claim.ownerId || "").toString().trim();
    const status = (claim.status || "").toString().trim().toLowerCase();
    claimantId = (claim.claimantId || "").toString().trim();

    if (finderId !== actorId && !hasAdminClaim(request)) {
      throw new HttpsError("permission-denied", "Only the finder can reject this claim.");
    }
    if (status !== "pending") {
      throw new HttpsError("failed-precondition", "Only pending claims can be rejected.");
    }

    attempts = Math.max(0, toNumber(claim.attempts, 0)) + 1;
    tx.set(
      claimRef,
      {
        status: "rejected",
        attempts,
        rejectionReason: attempts >= CLAIM_LOCK_ATTEMPTS
          ? "max_attempts_reached"
          : "finder_rejected",
        reviewedAt: FieldValue.serverTimestamp(),
        reviewedBy: actorId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });

  if (claimantId) {
    await Promise.all([
      db.collection("users").doc(claimantId).set(
        {
          rejectedClaimsCount: FieldValue.increment(1),
          stats: { failedClaims: FieldValue.increment(1) },
          trustSignals: {
            failedClaims: FieldValue.increment(1),
            lastMeaningfulActionAt: FieldValue.serverTimestamp(),
          },
        },
        { merge: true }
      ),
      recomputeTrustScoreForUser(claimantId),
    ]);
  }

  return {
    ok: true,
    claimId,
    status: "rejected",
    attempts,
    message: attempts >= CLAIM_LOCK_ATTEMPTS
      ? "Claim rejected. Max attempts reached for this item."
      : "Claim rejected.",
  };
});

exports.completeClaimRequest = onCallV1(async (request) => {
  assertAuthenticatedUser(request);
  const actorId = request.auth.uid;
  const claimId = (request.data?.claimId || "").toString().trim();
  if (!claimId) {
    throw new HttpsError("invalid-argument", "claimId is required.");
  }

  const claimRef = db.collection("claims").doc(claimId);
  let claimantId = "";
  let ownerId = "";
  let itemId = "";

  await db.runTransaction(async (tx) => {
    const claimSnap = await tx.get(claimRef);
    if (!claimSnap.exists) {
      throw new HttpsError("not-found", "Claim not found.");
    }
    const claim = claimSnap.data() || {};
    if ((claim.status || "").toString() !== "accepted") {
      throw new HttpsError(
        "failed-precondition",
        "Only accepted claims can be completed."
      );
    }

    claimantId = (claim.claimantId || "").toString().trim();
    itemId = (claim.itemId || "").toString().trim();
    if (!claimantId || !itemId) {
      throw new HttpsError("failed-precondition", "Claim data is incomplete.");
    }

    const itemRef = db.collection("items").doc(itemId);
    const itemSnap = await tx.get(itemRef);
    if (!itemSnap.exists) {
      throw new HttpsError("not-found", "Item not found.");
    }
    const item = itemSnap.data() || {};
    ownerId = resolveOwnerId(item);
    if (!ownerId) {
      throw new HttpsError("failed-precondition", "Item owner is missing.");
    }
    if (actorId !== ownerId && !hasAdminClaim(request)) {
      throw new HttpsError(
        "permission-denied",
        "Only the item owner can complete this claim."
      );
    }

    tx.set(
      claimRef,
      {
        status: "completed",
        completedAt: FieldValue.serverTimestamp(),
        completedBy: actorId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    tx.set(
      itemRef,
      {
        status: "recovered",
        resolvedAt: FieldValue.serverTimestamp(),
        activeClaimId: claimId,
        claimedBy: claimantId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    tx.set(
      db.collection("users").doc(ownerId),
      {
        stats: {
          successfulReturns: FieldValue.increment(1),
          verifiedReports: FieldValue.increment(1),
        },
        trustSignals: {
          successfulReturns: FieldValue.increment(1),
          verifiedReports: FieldValue.increment(1),
          lastMeaningfulActionAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );

    tx.set(
      db.collection("trustAuditTrail").doc(),
      {
        claimId,
        itemId,
        ownerId,
        claimantId,
        event: "claim_completed",
        modelVersion: TRUST_MODEL_VERSION,
        createdAt: FieldValue.serverTimestamp(),
      }
    );
  });

  await Promise.all([
    recomputeTrustScoreForUser(ownerId),
    recomputeTrustScoreForUser(claimantId),
    evaluateSuspiciousForUser(claimantId),
  ]);

  try {
    await Promise.all([
      sendEmailIfEnabled(ownerId, {
        subject: "Found it: handover completed",
        text: "You completed a claim handover. Trust score has been updated.",
      }),
      sendEmailIfEnabled(claimantId, {
        subject: "Found it: item returned",
        text: "Your accepted claim was marked completed. Thank you for confirming.",
      }),
    ]);
  } catch (e) {
    console.error("Failed to queue claim completion emails", { claimId, error: e.message });
  }

  return {
    ok: true,
    claimId,
    itemId,
    status: "completed",
    message: "Claim completed and trust recalculated.",
  };
});

exports.getAdminAnalytics = onCallV1(async (request) => {
  await assertAdmin(request);

  const [usersSnap, itemsSnap, claimsSnap, flaggedSnap] = await Promise.all([
    db.collection("users").get(),
    db.collection("items").get(),
    db.collection("claims").get(),
    db.collection("flaggedAccounts").get(),
  ]);

  const users = usersSnap.docs.map((d) => d.data());
  const items = itemsSnap.docs.map((d) => d.data());
  const claims = claimsSnap.docs.map((d) => d.data());

  const totalUsers = users.length;
  const totalLostItems = items.filter((i) => i.type === "lost").length;
  const totalFoundItems = items.filter((i) => i.type === "found").length;
  const totalMatchedItems = items.filter((i) => i.status === "matched").length;
  const totalResolvedItems = items.filter((i) => i.status === "resolved").length;
  const recoveryRate = totalLostItems === 0 ? 0 : (totalResolvedItems / totalLostItems) * 100;

  const now = new Date();
  const start = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
  start.setUTCDate(start.getUTCDate() - 6);
  const dayKeys = [];
  for (let i = 0; i < 7; i++) {
    const d = new Date(start);
    d.setUTCDate(start.getUTCDate() + i);
    dayKeys.push(dayKey(d));
  }
  const dailyNewUsersMap = Object.fromEntries(dayKeys.map((k) => [k, 0]));
  const itemsPerDayMap = Object.fromEntries(dayKeys.map((k) => [k, 0]));

  for (const u of users) {
    const dt = u.createdAt?.toDate?.() || u.dateJoined?.toDate?.();
    if (!dt) continue;
    const key = dayKey(dt);
    if (key in dailyNewUsersMap) dailyNewUsersMap[key] += 1;
  }
  for (const item of items) {
    const dt = item.createdAt?.toDate?.();
    if (!dt) continue;
    const key = dayKey(dt);
    if (key in itemsPerDayMap) itemsPerDayMap[key] += 1;
  }

  const claimStatsByUser = {};
  const last24h = new Date(now.getTime() - 24 * 60 * 60 * 1000);
  for (const claim of claims) {
    const uid = claim.claimantId;
    if (!uid) continue;
    if (!claimStatsByUser[uid]) {
      claimStatsByUser[uid] = { claims24h: 0, rejectedClaims: 0, totalClaims: 0 };
    }
    claimStatsByUser[uid].totalClaims += 1;
    if (claim.status === "rejected") claimStatsByUser[uid].rejectedClaims += 1;
    const createdAt = claim.createdAt?.toDate?.();
    if (createdAt && createdAt >= last24h) claimStatsByUser[uid].claims24h += 1;
  }

  const flaggedUsers = flaggedSnap.docs.map((d) => d.data());
  const flaggedMap = {};
  for (const row of flaggedUsers) flaggedMap[row.userId] = row;
  for (const [uid, stats] of Object.entries(claimStatsByUser)) {
    if (!flaggedMap[uid] && (stats.claims24h > CLAIMS_24H_THRESHOLD || stats.rejectedClaims >= REJECTED_CLAIMS_THRESHOLD)) {
      flaggedUsers.push({
        userId: uid,
        reasons: [
          ...(stats.claims24h > CLAIMS_24H_THRESHOLD ? ["high_claim_velocity_24h"] : []),
          ...(stats.rejectedClaims >= REJECTED_CLAIMS_THRESHOLD ? ["repeated_rejected_claims"] : []),
        ],
        claims24h: stats.claims24h,
        rejectedClaims: stats.rejectedClaims,
        totalClaims: stats.totalClaims,
      });
    }
  }

  return {
    totalUsers,
    totalLostItems,
    totalFoundItems,
    totalMatchedItems,
    totalResolvedItems,
    recoveryRate,
    dailyNewUsers: dayKeys.map((k) => dailyNewUsersMap[k]),
    itemsPerDay: dayKeys.map((k) => itemsPerDayMap[k]),
    suspiciousUsers: flaggedUsers.length,
    flaggedUsers,
  };
});

exports.adminReviewClaim = onCallV1(async (request) => {
  await assertAdmin(request);

  const actorId = request.auth.uid;
  const claimId = (request.data?.claimId || "").toString().trim();
  const requestedStatus = (request.data?.status || "").toString().trim().toLowerCase();
  const nextStatus = requestedStatus === "approved" ? "admin_approved" : requestedStatus;

  if (!claimId) {
    throw new HttpsError("invalid-argument", "claimId is required.");
  }
  if (!["accepted", "rejected", "admin_approved"].includes(nextStatus)) {
    throw new HttpsError("invalid-argument", "status must be approved or rejected.");
  }

  const claimRef = db.collection("claims").doc(claimId);
  let beforeStatus = "";
  let itemId = "";
  let claimantId = "";
  let ownerId = "";

  await db.runTransaction(async (tx) => {
    const claimSnap = await tx.get(claimRef);
    if (!claimSnap.exists) {
      throw new HttpsError("not-found", "Claim not found.");
    }
    const claim = claimSnap.data() || {};
    beforeStatus = (claim.status || "").toString();
    itemId = (claim.itemId || "").toString();
    claimantId = (claim.claimantId || "").toString();

    if (!["pending", "finder_confirmed"].includes(beforeStatus)) {
      throw new HttpsError(
        "failed-precondition",
        "Only pending or finder-confirmed claims can be reviewed."
      );
    }

    const itemRef = db.collection("items").doc(itemId);
    const itemSnap = await tx.get(itemRef);
    const item = itemSnap.data() || {};
    ownerId = resolveOwnerId(item);

    if (nextStatus === "accepted") {
      tx.set(
        claimRef,
        {
          status: "accepted",
          acceptedAt: FieldValue.serverTimestamp(),
          acceptedBy: actorId,
          ownerId,
          finderId: ownerId,
          reviewedAt: FieldValue.serverTimestamp(),
          reviewedBy: actorId,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      tx.set(
        itemRef,
        {
          status: "claimed",
          activeClaimId: claimId,
          claimedBy: claimantId,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      return;
    }

    if (nextStatus === "admin_approved") {
      tx.set(
        claimRef,
        {
          status: "admin_approved",
          adminApprovedAt: FieldValue.serverTimestamp(),
          adminApprovedBy: actorId,
          reviewedAt: FieldValue.serverTimestamp(),
          reviewedBy: actorId,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      tx.set(
        itemRef,
        {
          status: "recovered",
          resolvedAt: FieldValue.serverTimestamp(),
          activeClaimId: claimId,
          claimedBy: claimantId,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      return;
    }

    tx.set(
      claimRef,
      {
        status: "rejected",
        rejectionReason: "admin_rejected",
        reviewedAt: FieldValue.serverTimestamp(),
        reviewedBy: actorId,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });

  if (nextStatus === "accepted" || nextStatus === "admin_approved") {
    await Promise.all([
      recomputeTrustScoreForUser(claimantId),
      recomputeTrustScoreForUser(ownerId),
    ]);
  }

  await writeAdminAuditLog({
    actorId,
    action: "claim_review",
    targetCollection: "claims",
    targetId: claimId,
    details: {
      beforeStatus,
      afterStatus: nextStatus,
      itemId,
    },
  });

  return { ok: true, claimId, status: nextStatus };
});

exports.onTrustLogCreated = onDocumentCreatedV1("trustLogs/{logId}", async (event) => {
  const snap = event.data;
  if (!snap) return;
  const data = snap.data();

  const userId = data.userId;
  const actionType = data.actionType;
  if (!userId || !actionType || !(actionType in TRUST_POINT_RULES)) {
    return;
  }

  const points = TRUST_POINT_RULES[actionType];
  const userRef = db.collection("users").doc(userId);
  const logRef = db.collection("trustLogs").doc(event.params.logId);

  await db.runTransaction(async (tx) => {
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) {
      return;
    }
    const signalPatch = {
      stats: {},
      trustSignals: {
        lastMeaningfulActionAt: FieldValue.serverTimestamp(),
      },
    };
    if (actionType === "successful_return") {
      signalPatch.stats.successfulReturns = FieldValue.increment(1);
      signalPatch.stats.verifiedReports = FieldValue.increment(1);
      signalPatch.trustSignals.successfulReturns = FieldValue.increment(1);
      signalPatch.trustSignals.verifiedReports = FieldValue.increment(1);
    } else if (actionType === "report_found") {
      signalPatch.stats.verifiedReports = FieldValue.increment(1);
      signalPatch.trustSignals.verifiedReports = FieldValue.increment(1);
    } else if (actionType === "false_claim") {
      signalPatch.stats.penalties = FieldValue.increment(1);
      signalPatch.trustSignals.confirmedPenalties = FieldValue.increment(1);
    }
    tx.set(userRef, signalPatch, { merge: true });

    tx.set(
      logRef,
      {
        points,
      },
      { merge: true }
    );
  });

  await recomputeTrustScoreForUser(userId);
});

exports.onClaimStatusUpdated = onDocumentUpdatedV1("claims/{claimId}", async (event) => {
  const before = event.data?.before?.data();
  const after = event.data?.after?.data();
  if (!before || !after) return;

  const prevStatus = (before.status || "").toString();
  const nextStatus = (after.status || "").toString();
  if (!nextStatus || prevStatus === nextStatus) return;

  const claimId = event.params.claimId;
  const itemId = (after.itemId || "").toString();
  const claimantId = (after.claimantId || "").toString();
  const ownerId = (after.ownerId || after.finderId || "").toString();
  if (!itemId || !claimantId || !ownerId) return;

  const normalizedPrevStatus = prevStatus.trim().toLowerCase();
  const normalizedNextStatus = nextStatus.trim().toLowerCase();
  const reviewedStatuses = new Set(["approved", "accepted", "completed", "rejected"]);
  const claimRef = db.collection("claims").doc(claimId);
  const claimantRef = db.collection("users").doc(claimantId);

  const itemSnap = await db.collection("items").doc(itemId).get();
  const itemData = itemSnap.data() || {};
  const itemLabel = (itemData.title || itemData.category || "your item").toString();

  const shouldCaptureConfidence =
    reviewedStatuses.has(normalizedNextStatus) && !after.trustConfidenceAppliedAt;

  let claimantPatched = false;
  let ignoredRejection = false;

  if (shouldCaptureConfidence) {
    const reviewSnap = await claimRef.collection("private").doc("review").get();
    const reviewData = reviewSnap.data() || {};
    const confidence = computeClaimConfidenceScore({
      answers: reviewData.answers,
      questions: itemData.verificationQuestions,
      outcomeStatus: normalizedNextStatus,
      attempts: after.attempts,
    });

    await claimRef.set(
      {
        confidenceScore: confidence.score,
        confidenceMode: confidence.mode,
        confidenceQuestionCount: confidence.questionCount,
        trustConfidenceAppliedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    await claimantRef.set(
      {
        stats: {
          confidenceSum: FieldValue.increment(confidence.score),
          confidenceCount: FieldValue.increment(1),
        },
        trustSignals: {
          confidenceSum: FieldValue.increment(confidence.score),
          confidenceCount: FieldValue.increment(1),
          lastMeaningfulActionAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
    claimantPatched = true;
  }

  // Rejected claims increase failed-attempt signal, while severe reasons add penalties.
  if (normalizedNextStatus === "rejected") {
    const rejectionReason = (after.rejectionReason || after.verificationDecision || "")
      .toString()
      .trim()
      .toLowerCase();
    ignoredRejection =
      rejectionReason === "item_claimed_elsewhere" ||
      rejectionReason === "auto_closed_claim_taken";

    if (!ignoredRejection) {
      const patch = {
        rejectedClaimsCount: FieldValue.increment(1),
        stats: {
          failedClaims: FieldValue.increment(1),
        },
        trustSignals: {
          failedClaims: FieldValue.increment(1),
          lastMeaningfulActionAt: FieldValue.serverTimestamp(),
        },
      };

      if (rejectionShouldApplyPenalty(rejectionReason)) {
        patch.stats.penalties = FieldValue.increment(1);
        patch.trustSignals.confirmedPenalties = FieldValue.increment(1);
      }

      await claimantRef.set(patch, { merge: true });
      claimantPatched = true;
    }
  }

  if (claimantPatched || normalizedNextStatus === "accepted" || normalizedNextStatus === "approved" ||
      normalizedNextStatus === "completed") {
    await recomputeTrustScoreForUser(claimantId);
  }
  if (normalizedNextStatus === "accepted" || normalizedNextStatus === "approved" ||
      normalizedNextStatus === "completed") {
    await recomputeTrustScoreForUser(ownerId);
  }
  if (normalizedNextStatus === "rejected" && !ignoredRejection) {
    await evaluateSuspiciousForUser(claimantId);
  }

  try {
    const statusWord = nextStatus === "approved" ? "accepted" : nextStatus;
    await Promise.all([
      sendEmailIfEnabled(claimantId, {
        subject: `Found it: claim ${statusWord}`,
        text: `Your claim for "${itemLabel}" is now ${statusWord}.`,
      }),
      sendEmailIfEnabled(ownerId, {
        subject: "Found it: claim status updated",
        text: `A claim for "${itemLabel}" is now ${statusWord}.`,
      }),
    ]);
  } catch (e) {
    console.error("Failed to queue claim status email", {
      claimId,
      status: nextStatus,
      error: e.message,
    });
  }
});

exports.onClaimCreated = onDocumentCreatedV1("claims/{claimId}", async (event) => {
  const data = event.data?.data();
  if (!data?.claimantId) return;
  await evaluateSuspiciousForUser(data.claimantId);
  await recomputeTrustScoreForUser(data.claimantId);

  const claimId = event.params.claimId;
  try {
    const itemId = (data.itemId || "").toString();
    const finderId = (data.ownerId || data.finderId || "").toString();
    const claimantId = (data.claimantId || "").toString();
    let itemLabel = "your item";
    if (itemId) {
      const itemSnap = await db.collection("items").doc(itemId).get();
      const itemData = itemSnap.data() || {};
      itemLabel = (itemData.title || itemData.category || itemLabel).toString();
    }

    await Promise.all([
      sendEmailIfEnabled(finderId, {
        subject: "Found it: new claim request",
        text: `A new claim was submitted for "${itemLabel}". Claim ID: ${claimId}.`,
      }),
      sendEmailIfEnabled(claimantId, {
        subject: "Found it: claim submitted",
        text: `Your claim for "${itemLabel}" was submitted and is pending review.`,
      }),
    ]);
  } catch (e) {
    console.error("Failed to queue claim created email", { claimId, error: e.message });
  }
});

exports.onItemCreated = onDocumentCreatedV1("items/{itemId}", async (event) => {
  const itemId = (event.params?.itemId || "").toString().trim();
  const itemData = event.data?.data() || {};
  if (!itemId || !itemData) return;

  try {
    await evaluatePotentialMatchesForItem(itemId, itemData);
  } catch (e) {
    console.error("Failed to evaluate item matches", {
      itemId,
      error: e.message,
    });
  }

  const ownerId = itemOwnerId(itemData);
  if (ownerId) {
    try {
      await recomputeTrustScoreForUser(ownerId);
    } catch (e) {
      console.error("Failed to recompute trust on item create", {
        itemId,
        ownerId,
        error: e.message,
      });
    }
  }
});

exports.onChatMessageCreated = onDocumentCreatedV1("chats/{chatId}/messages/{messageId}", async (event) => {
  const data = event.data?.data();
  if (!data) return;

  const senderId = (data.senderId || "").toString().trim();
  const message = (data.message || "").toString().trim();
  if (!senderId || !message || data.deleted === true) return;

  const chatId = event.params.chatId;
  try {
    const chatSnap = await db.collection("chats").doc(chatId).get();
    if (!chatSnap.exists) return;

    const participantsRaw = chatSnap.data()?.participants;
    const participants = Array.isArray(participantsRaw)
      ? participantsRaw.map((uid) => (uid || "").toString().trim()).filter((uid) => uid)
      : [];
    const recipientId = participants.find((uid) => uid !== senderId);
    if (!recipientId) return;

    await sendEmailIfEnabled(recipientId, {
      subject: "Found it: new chat message",
      text: `You received a new message: "${truncateText(message)}"`,
    });
  } catch (e) {
    console.error("Failed to queue chat message email", {
      chatId,
      messageId: event.params.messageId,
      error: e.message,
    });
  }
});

exports.onUserCreated = onDocumentCreatedV1("users/{userId}", async (event) => {
  const userId = event.params.userId;
  const userData = event.data?.data() || {};
  const role = userData.role || "user";
  try {
    await syncRoleClaims(userId, role);
  } catch (e) {
    console.error("Failed to sync claims on user create", { userId, error: e.message });
  }
  try {
    await db.collection("users").doc(userId).set(
      {
        trustScore: 0,
        trustTier: "neutral",
        stats: {
          successfulReturns: 0,
          verifiedReports: 0,
          penalties: 0,
          failedClaims: 0,
          confidenceSum: 0,
          confidenceCount: 0,
        },
        trustSignals: {
          successfulReturns: 0,
          verifiedReports: 0,
          confirmedPenalties: 0,
          failedClaims: 0,
          confidenceSum: 0,
          confidenceCount: 0,
          lastMeaningfulActionAt: FieldValue.serverTimestamp(),
        },
        trustModelVersion: TRUST_MODEL_VERSION,
      },
      { merge: true }
    );
    await recomputeTrustScoreForUser(userId);
  } catch (e) {
    console.error("Failed to initialize trust signals on user create", { userId, error: e.message });
  }
  await evaluateSuspiciousForUser(userId);
});

exports.onUserUpdated = onDocumentUpdatedV1("users/{userId}", async (event) => {
  const userId = event.params.userId;
  const before = event.data?.before?.data() || {};
  const after = event.data?.after?.data() || {};

  if (before.role !== after.role) {
    try {
      await syncRoleClaims(userId, after.role || "user");
    } catch (e) {
      console.error("Failed to sync claims on role update", { userId, error: e.message });
    }
  }

  if (before.deviceId !== after.deviceId) {
    await evaluateSuspiciousForUser(userId);
    if (after.deviceId) {
      const sameDevice = await db.collection("users").where("deviceId", "==", after.deviceId).get();
      await Promise.all(sameDevice.docs.map((doc) => evaluateSuspiciousForUser(doc.id)));
    }
  }
});
