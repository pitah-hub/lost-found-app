import { initializeApp } from "https://www.gstatic.com/firebasejs/10.13.2/firebase-app.js";
import {
  getAuth,
  onAuthStateChanged,
  signInWithEmailAndPassword,
  signOut,
} from "https://www.gstatic.com/firebasejs/10.13.2/firebase-auth.js";
import {
  addDoc,
  collection,
  doc,
  getDoc,
  getDocs,
  getFirestore,
  limit,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
  where,
} from "https://www.gstatic.com/firebasejs/10.13.2/firebase-firestore.js";
import {
  getFunctions,
  httpsCallable,
} from "https://www.gstatic.com/firebasejs/10.13.2/firebase-functions.js";

const firebaseConfig = {
  apiKey: "AIzaSyAicJXUtCeiRqy6DZT2rsYQBjFdTe9hDpc",
  authDomain: "com-android-application-2c06a.firebaseapp.com",
  projectId: "com-android-application-2c06a",
  storageBucket: "com-android-application-2c06a.firebasestorage.app",
  messagingSenderId: "533009465225",
  appId: "1:533009465225:android:92a03b7c0d5c2355beab58",
};

const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const db = getFirestore(app);
const functions = getFunctions(app);
const UID_ADMIN_OVERRIDE = "6Ifs7vNn7EXiUsfGaQFddLqOroC3";
const SYSTEM_HEALTH_THRESHOLDS = {
  errorRateWarningPct: 8,
  errorRateCriticalPct: 18,
  pendingModerationWarning: 5,
  pendingModerationCritical: 12,
  staleRefreshWarningSec: 180,
  staleRefreshCriticalSec: 600,
};

const state = {
  user: null,
  profile: null,
  watchers: [],
  refreshTimer: null,
  refreshing: false,
  cloudFunctionsAvailable: true,
  roleManagerUsersCache: [],
  selectedRoleUserIds: new Set(),
  statsUsersCache: [],
  statsItemsCache: [],
  statsClaimsCache: [],
  statsResolvedByDay: {},
  systemHealth: {
    pendingClaims: 0,
    suspiciousUsers: 0,
    approvedClaims: 0,
    rejectedClaims: 0,
    lastRefreshAt: null,
  },
};

const ui = {
  loginSection: document.getElementById("loginSection"),
  unauthorizedSection: document.getElementById("unauthorizedSection"),
  adminSection: document.getElementById("adminSection"),
  loginForm: document.getElementById("loginForm"),
  loginBtn: document.getElementById("loginBtn"),
  emailInput: document.getElementById("emailInput"),
  passwordInput: document.getElementById("passwordInput"),
  authError: document.getElementById("authError"),
  adminIdentity: document.getElementById("adminIdentity"),
  signOutBtn: document.getElementById("signOutBtn"),
  refreshBtn: document.getElementById("refreshBtn"),
  claimsBody: document.getElementById("claimsBody"),
  itemsBody: document.getElementById("itemsBody"),
  usersBody: document.getElementById("usersBody"),
  auditBody: document.getElementById("auditBody"),
  roleSearchInput: document.getElementById("roleSearchInput"),
  roleManagerCount: document.getElementById("roleManagerCount"),
  roleSelectedCount: document.getElementById("roleSelectedCount"),
  roleSelectAll: document.getElementById("roleSelectAll"),
  bulkPromoteBtn: document.getElementById("bulkPromoteBtn"),
  bulkDemoteBtn: document.getElementById("bulkDemoteBtn"),
  bulkRollbackBtn: document.getElementById("bulkRollbackBtn"),
  bulkClearBtn: document.getElementById("bulkClearBtn"),
  roleUsersBody: document.getElementById("roleUsersBody"),
  pendingCount: document.getElementById("pendingCount"),
  mTotalUsers: document.getElementById("mTotalUsers"),
  mLostItems: document.getElementById("mLostItems"),
  mFoundItems: document.getElementById("mFoundItems"),
  mMatchedItems: document.getElementById("mMatchedItems"),
  mResolvedItems: document.getElementById("mResolvedItems"),
  mSuspiciousUsers: document.getElementById("mSuspiciousUsers"),
  mPendingClaims: document.getElementById("mPendingClaims"),
  mApprovedClaims: document.getElementById("mApprovedClaims"),
  mRejectedClaims: document.getElementById("mRejectedClaims"),
  mRecoveryRate: document.getElementById("mRecoveryRate"),
  mAvgReviewTime: document.getElementById("mAvgReviewTime"),
  mActiveAdmins: document.getElementById("mActiveAdmins"),
  trendsBody: document.getElementById("trendsBody"),
  exportUsersBtn: document.getElementById("exportUsersBtn"),
  exportItemsBtn: document.getElementById("exportItemsBtn"),
  exportClaimsBtn: document.getElementById("exportClaimsBtn"),
  exportAuditBtn: document.getElementById("exportAuditBtn"),
  hHealthStatus: document.getElementById("hHealthStatus"),
  hErrorRate: document.getElementById("hErrorRate"),
  hPendingModeration: document.getElementById("hPendingModeration"),
  hLastRefresh: document.getElementById("hLastRefresh"),
  toast: document.getElementById("toast"),
};

renderSystemHealth();

ui.loginForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  setAuthError("");
  ui.loginBtn.disabled = true;

  const email = ui.emailInput.value.trim();
  const password = ui.passwordInput.value.trim();

  try {
    await signInWithEmailAndPassword(auth, email, password);
  } catch (error) {
    setAuthError(error.message || "Failed to sign in.");
  } finally {
    ui.loginBtn.disabled = false;
  }
});

ui.signOutBtn.addEventListener("click", async () => {
  await signOut(auth);
});

ui.refreshBtn.addEventListener("click", async () => {
  await refreshDashboard({ showToast: true, includeStatistics: true, includeRoleManager: true });
});

ui.roleSearchInput.addEventListener("input", () => {
  renderRoleManagerRows(ui.roleSearchInput.value);
});

ui.roleSelectAll.addEventListener("change", () => {
  const visibleUsers = getFilteredRoleManagerUsers(ui.roleSearchInput.value);
  if (ui.roleSelectAll.checked) {
    for (const user of visibleUsers) {
      state.selectedRoleUserIds.add(text(user.id));
    }
  } else {
    for (const user of visibleUsers) {
      state.selectedRoleUserIds.delete(text(user.id));
    }
  }
  renderRoleManagerRows(ui.roleSearchInput.value);
});

ui.bulkPromoteBtn.addEventListener("click", async () => {
  try {
    await bulkChangeRoles("admin");
    toast("Bulk role update completed");
    await refreshDashboard({ showToast: false, includeStatistics: true, includeRoleManager: true });
  } catch (error) {
    toast(`Bulk update failed: ${error.message || error}`, true);
  }
});

ui.bulkDemoteBtn.addEventListener("click", async () => {
  try {
    await bulkChangeRoles("user");
    toast("Bulk role update completed");
    await refreshDashboard({ showToast: false, includeStatistics: true, includeRoleManager: true });
  } catch (error) {
    toast(`Bulk update failed: ${error.message || error}`, true);
  }
});

ui.bulkClearBtn.addEventListener("click", () => {
  state.selectedRoleUserIds.clear();
  renderRoleManagerRows(ui.roleSearchInput.value);
});

ui.bulkRollbackBtn.addEventListener("click", async () => {
  try {
    await rollbackLastBulkRoleChange();
    toast("Rollback completed");
    await refreshDashboard({ showToast: false, includeStatistics: true, includeRoleManager: true });
  } catch (error) {
    toast(`Rollback failed: ${error.message || error}`, true);
  }
});

ui.exportUsersBtn.addEventListener("click", async () => {
  await exportUsersCsv();
});

ui.exportItemsBtn.addEventListener("click", async () => {
  await exportItemsCsv();
});

ui.exportClaimsBtn.addEventListener("click", async () => {
  await exportClaimsCsv();
});

ui.exportAuditBtn.addEventListener("click", async () => {
  await exportAuditCsv();
});

onAuthStateChanged(auth, async (user) => {
  state.user = user;
  state.profile = null;
  stopAutoRefreshWatchers();

  if (!user) {
    showLogin();
    return;
  }

  try {
    let profile = await getUserProfile(user.uid);
    if (!profile && user.uid === UID_ADMIN_OVERRIDE) {
      await ensureBootstrapAdminProfile(user);
      profile = await getUserProfile(user.uid);
    }
    if (!profile) {
      setAuthError("User profile not found.");
      showLogin();
      await signOut(auth);
      return;
    }

    const hasAdminRole =
      text(profile.role).toLowerCase() === "admin" || user.uid === UID_ADMIN_OVERRIDE;
    if (!hasAdminRole) {
      setAuthError("This account is not an admin account.");
      showLogin();
      await signOut(auth);
      return;
    }

    state.profile = profile;
    showAdmin();
    ui.adminIdentity.textContent = `${profile.name || user.email || user.uid} - admin`;
    startAutoRefreshWatchers();
    await refreshDashboard({ showToast: false, includeStatistics: true, includeRoleManager: true });
  } catch (error) {
    setAuthError(error.message || "Failed to validate admin profile.");
    showLogin();
  }
});

async function ensureBootstrapAdminProfile(user) {
  const uid = text(user?.uid);
  if (!uid) return;
  if (uid !== UID_ADMIN_OVERRIDE) return;

  const fallbackName = text(user?.displayName) || text(user?.email).split("@")[0] || "Admin User";
  await setDoc(
    doc(db, "users", uid),
    {
      name: fallbackName,
      email: text(user?.email),
      role: "admin",
      status: "active",
      trustScore: 0,
      createdAt: serverTimestamp(),
      bootstrappedAdmin: true,
    },
    { merge: true }
  );
}

function startAutoRefreshWatchers() {
  stopAutoRefreshWatchers();

  const watchers = [
    query(collection(db, "claims"), where("status", "==", "finder_confirmed"), limit(25)),
    query(collection(db, "items"), orderBy("createdAt", "desc"), limit(25)),
    query(collection(db, "users"), limit(25)),
    query(collection(db, "adminAuditLogs"), orderBy("createdAt", "desc"), limit(10)),
  ];

  for (const q of watchers) {
    const unsubscribe = onSnapshot(
      q,
      () => scheduleAutoRefresh(),
      () => scheduleAutoRefresh()
    );
    state.watchers.push(unsubscribe);
  }

  scheduleAutoRefresh();
}

function stopAutoRefreshWatchers() {
  for (const unsubscribe of state.watchers) {
    try {
      unsubscribe();
    } catch (_) {}
  }
  state.watchers = [];

  if (state.refreshTimer) {
    window.clearTimeout(state.refreshTimer);
    state.refreshTimer = null;
  }
}

function scheduleAutoRefresh() {
  if (state.refreshTimer) window.clearTimeout(state.refreshTimer);
  state.refreshTimer = window.setTimeout(() => {
    refreshDashboard({ showToast: false, includeStatistics: false, includeRoleManager: false });
  }, 260);
}

async function refreshDashboard({
  showToast = false,
  includeStatistics = false,
  includeRoleManager = false,
} = {}) {
  if (!state.user || state.refreshing) return;

  state.refreshing = true;
  ui.refreshBtn.disabled = true;
  ui.refreshBtn.textContent = "Refreshing...";

  try {
    const tasks = [
      loadPendingClaims(),
      loadRecentItems(),
      loadUsers(),
      loadAuditTrail(),
    ];
    if (includeRoleManager) tasks.push(loadRoleManagerUsers());
    if (includeStatistics) tasks.push(loadMetrics(), loadWeeklyTrends());

    await Promise.all(tasks);
    state.systemHealth.lastRefreshAt = new Date();
    renderSystemHealth();
    if (showToast) toast("Dashboard refreshed");
  } catch (error) {
    renderSystemHealth();
    if (showToast) {
      toast(`Refresh failed: ${error.message || error}`, true);
    }
  } finally {
    state.refreshing = false;
    ui.refreshBtn.disabled = false;
    ui.refreshBtn.textContent = "Refresh";
  }
}

async function loadMetrics() {
  const fallback = await getFallbackMetrics();
  setMetrics(fallback);

  if (!state.cloudFunctionsAvailable) return;
  try {
    const callable = httpsCallable(functions, "getAdminAnalytics");
    const result = await callable();
    const data = result?.data || {};
    setMetrics({
      totalUsers: data.totalUsers ?? fallback.totalUsers,
      totalLostItems: data.totalLostItems ?? fallback.totalLostItems,
      totalFoundItems: data.totalFoundItems ?? fallback.totalFoundItems,
      totalMatchedItems: data.totalMatchedItems ?? fallback.totalMatchedItems,
      totalResolvedItems: data.totalResolvedItems ?? fallback.totalResolvedItems,
      suspiciousUsers: data.suspiciousUsers ?? fallback.suspiciousUsers,
      pendingClaims: fallback.pendingClaims,
      approvedClaims: fallback.approvedClaims,
      rejectedClaims: fallback.rejectedClaims,
      recoveryRate: data.recoveryRate ?? fallback.recoveryRate,
      avgReviewTimeHours: fallback.avgReviewTimeHours,
      activeAdmins: fallback.activeAdmins,
    });
  } catch (error) {
    const code = String(error?.code || "");
    if (
      code.includes("not-found") ||
      code.includes("unavailable") ||
      code.includes("internal") ||
      code.includes("permission-denied")
    ) {
      state.cloudFunctionsAvailable = false;
    }
    // Keep fallback numbers.
  }
}

async function getFallbackMetrics() {
  const [usersSnap, itemsSnap, claimsSnap] = await Promise.all([
    getDocs(query(collection(db, "users"), limit(1500))),
    getDocs(query(collection(db, "items"), limit(2500))),
    getDocs(query(collection(db, "claims"), limit(2500))),
  ]);
  const users = usersSnap.docs.map((d) => ({ id: d.id, ...d.data() }));
  const items = itemsSnap.docs.map((d) => ({ id: d.id, ...d.data() }));
  const claims = claimsSnap.docs.map((d) => ({ id: d.id, ...d.data() }));

  state.statsUsersCache = users;
  state.statsItemsCache = items;
  state.statsClaimsCache = claims;

  let lost = 0;
  let found = 0;
  let matched = 0;
  let resolved = 0;
  for (const item of items) {
    const type = text(item.type).toLowerCase();
    const status = text(item.status).toLowerCase();
    if (type === "lost") lost += 1;
    if (type === "found") found += 1;
    if (status === "matched") matched += 1;
    if (status === "resolved" || status === "recovered") resolved += 1;
  }

  let suspicious = 0;
  let activeAdmins = 0;
  for (const data of users) {
    if (data.suspicious === true) suspicious += 1;
    if (text(data.role).toLowerCase() === "admin" && text(data.status).toLowerCase() !== "suspended") {
      activeAdmins += 1;
    }
  }

  const claimStats = computeClaimStats(claims);
  const recoveryRate = lost > 0 ? (resolved / lost) * 100 : 0;

  return {
    totalUsers: users.length,
    totalLostItems: lost,
    totalFoundItems: found,
    totalMatchedItems: matched,
    totalResolvedItems: resolved,
    suspiciousUsers: suspicious,
    pendingClaims: claimStats.pendingClaims,
    approvedClaims: claimStats.approvedClaims,
    rejectedClaims: claimStats.rejectedClaims,
    avgReviewTimeHours: claimStats.avgReviewTimeHours,
    activeAdmins,
    recoveryRate,
  };
}

function setMetrics(metrics) {
  ui.mTotalUsers.textContent = value(metrics.totalUsers);
  ui.mLostItems.textContent = value(metrics.totalLostItems);
  ui.mFoundItems.textContent = value(metrics.totalFoundItems);
  ui.mMatchedItems.textContent = value(metrics.totalMatchedItems);
  ui.mResolvedItems.textContent = value(metrics.totalResolvedItems);
  ui.mSuspiciousUsers.textContent = value(metrics.suspiciousUsers);
  ui.mPendingClaims.textContent = value(metrics.pendingClaims);
  ui.mApprovedClaims.textContent = value(metrics.approvedClaims);
  ui.mRejectedClaims.textContent = value(metrics.rejectedClaims);
  ui.mRecoveryRate.textContent = Number.isFinite(metrics.recoveryRate)
    ? `${Number(metrics.recoveryRate).toFixed(1)}%`
    : "-";
  ui.mAvgReviewTime.textContent = Number.isFinite(metrics.avgReviewTimeHours)
    ? `${Number(metrics.avgReviewTimeHours).toFixed(1)}h`
    : "-";
  ui.mActiveAdmins.textContent = value(metrics.activeAdmins);

  state.systemHealth.suspiciousUsers = safeCount(metrics.suspiciousUsers);
  state.systemHealth.pendingClaims = safeCount(metrics.pendingClaims);
  state.systemHealth.approvedClaims = safeCount(metrics.approvedClaims);
  state.systemHealth.rejectedClaims = safeCount(metrics.rejectedClaims);
  renderSystemHealth();
}

async function loadWeeklyTrends() {
  if (
    state.statsUsersCache.length === 0 &&
    state.statsItemsCache.length === 0 &&
    state.statsClaimsCache.length === 0
  ) {
    await getFallbackMetrics();
  }

  const users = state.statsUsersCache;
  const items = state.statsItemsCache;
  const claims = state.statsClaimsCache;
  const dayKeys = getLastUtcDayKeys(7);

  const userMap = Object.fromEntries(dayKeys.map((key) => [key, 0]));
  const itemMap = Object.fromEntries(dayKeys.map((key) => [key, 0]));
  const claimMap = Object.fromEntries(dayKeys.map((key) => [key, 0]));
  const resolvedMap = Object.fromEntries(dayKeys.map((key) => [key, 0]));

  for (const user of users) {
    const key = utcDayKey(toDate(user.createdAt));
    if (key in userMap) userMap[key] += 1;
  }
  for (const item of items) {
    const createdKey = utcDayKey(toDate(item.createdAt));
    if (createdKey in itemMap) itemMap[createdKey] += 1;

    if (text(item.status).toLowerCase() === "resolved") {
      const resolvedKey = utcDayKey(toDate(item.resolvedAt) || toDate(item.updatedAt));
      if (resolvedKey in resolvedMap) resolvedMap[resolvedKey] += 1;
    }
  }
  for (const claim of claims) {
    const key = utcDayKey(toDate(claim.createdAt));
    if (key in claimMap) claimMap[key] += 1;
  }

  ui.trendsBody.innerHTML = "";
  for (const key of dayKeys) {
    const tr = document.createElement("tr");
    tr.innerHTML = `
      <td>${escapeHtml(prettyDay(key))}</td>
      <td>${escapeHtml(String(userMap[key] || 0))}</td>
      <td>${escapeHtml(String(itemMap[key] || 0))}</td>
      <td>${escapeHtml(String(claimMap[key] || 0))}</td>
      <td>${escapeHtml(String(resolvedMap[key] || 0))}</td>
    `;
    ui.trendsBody.appendChild(tr);
  }
}

async function loadPendingClaims() {
  const pendingSnap = await getDocs(
    query(collection(db, "claims"), where("status", "==", "finder_confirmed"), limit(50))
  );
  const claims = pendingSnap.docs.map((d) => ({ id: d.id, ...d.data() }));
  claims.sort((a, b) => toMillis(b.createdAt) - toMillis(a.createdAt));
  ui.pendingCount.textContent = `${claims.length}`;
  state.systemHealth.pendingClaims = claims.length;
  renderSystemHealth();

  if (claims.length === 0) {
    ui.claimsBody.innerHTML =
      '<tr><td colspan="5" class="empty-cell">No claims awaiting approval.</td></tr>';
    return;
  }

  const itemIds = unique(claims.map((c) => text(c.itemId)).filter(Boolean));
  const claimantIds = unique(claims.map((c) => text(c.claimantId)).filter(Boolean));
  const finderIds = unique(claims.map((c) => text(c.finderId)).filter(Boolean));

  const [itemMap, claimantMap, finderMap] = await Promise.all([
    fetchMap("items", itemIds),
    fetchMap("users", claimantIds),
    fetchMap("users", finderIds),
  ]);

  ui.claimsBody.innerHTML = "";
  for (const claim of claims) {
    const claimDocId = claim.id;
    const item = itemMap.get(text(claim.itemId));
    const claimant = claimantMap.get(text(claim.claimantId));
    const finder = finderMap.get(text(claim.finderId));

    const tr = document.createElement("tr");
    tr.innerHTML = `
      <td>
        <strong>${escapeHtml(itemTitle(item, claim.itemId))}</strong><br />
        <span class="muted">${escapeHtml(text(claim.itemId))}</span>
      </td>
      <td>${escapeHtml(userLabel(claimant, claim.claimantId))}</td>
      <td>${escapeHtml(userLabel(finder, claim.finderId))}</td>
      <td>${escapeHtml(timeAgo(claim.createdAt))}</td>
      <td>
        <div class="action-row">
          <button class="btn btn-primary btn-small" data-action="approve" data-id="${escapeAttr(
            claimDocId
          )}">Approve Recovery</button>
          <button class="btn btn-danger btn-small" data-action="reject" data-id="${escapeAttr(
            claimDocId
          )}">Reject</button>
        </div>
      </td>
    `;
    ui.claimsBody.appendChild(tr);
  }

  ui.claimsBody.querySelectorAll("button[data-action]").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const claimId = btn.getAttribute("data-id");
      const action = btn.getAttribute("data-action");
      if (!claimId || !action) return;

      btn.disabled = true;
      try {
        await reviewClaim(claimId, action === "approve" ? "approved" : "rejected");
        toast(`Claim ${action}d`);
        await refreshDashboard({ showToast: false, includeStatistics: true });
      } catch (error) {
        toast(`Failed to ${action} claim: ${error.message || error}`, true);
      } finally {
        btn.disabled = false;
      }
    });
  });
}

async function reviewClaim(claimId, status) {
  if (!state.user) throw new Error("Not authenticated.");

  if (state.cloudFunctionsAvailable) {
    try {
      const callable = httpsCallable(functions, "adminReviewClaim");
      await callable({ claimId, status });
      return;
    } catch (error) {
      const code = String(error?.code || "");
      const softCodes = ["not-found", "unavailable", "internal", "permission-denied"];
      if (!softCodes.some((it) => code.includes(it))) throw error;
      state.cloudFunctionsAvailable = false;
    }
  }

  // Spark-safe fallback path when callable is not deployed.
  const claimRef = doc(db, "claims", claimId);
  const claimSnap = await getDoc(claimRef);
  if (!claimSnap.exists()) throw new Error("Claim not found.");

  const claim = claimSnap.data() || {};
  const previousClaimStatus = text(claim.status).toLowerCase();
  if (previousClaimStatus !== "finder_confirmed") {
    throw new Error("Only finder-confirmed claims can be reviewed.");
  }

  const batch = writeBatch(db);
  const normalizedStatus = status === "approved" ? "admin_approved" : status;
  batch.update(claimRef, {
    status: normalizedStatus,
    reviewedAt: serverTimestamp(),
    reviewedBy: state.user.uid,
  });

  const itemId = text(claim.itemId);
  let itemStatusAfter = "";
  if (itemId) {
    const itemRef = doc(db, "items", itemId);
    const itemSnap = await getDoc(itemRef);
    if (itemSnap.exists()) {
      const item = itemSnap.data() || {};
      const itemType = text(item.type).toLowerCase();
      const fallbackOpenStatus = itemType === "lost" ? "open" : "matched";
      itemStatusAfter = normalizedStatus === "admin_approved"
        ? "recovered"
        : fallbackOpenStatus;

      const itemPatch = {
        status: itemStatusAfter,
        pendingClaimId: null,
        pendingClaimantId: null,
        pendingAt: null,
        updatedAt: serverTimestamp(),
        updatedByAdmin: state.user.uid,
      };
      if (status === "approved") {
        itemPatch.resolvedAt = serverTimestamp();
        itemPatch.resolvedBy = state.user.uid;
      }
      batch.set(itemRef, itemPatch, { merge: true });
    }
  }

  const auditRef = doc(collection(db, "adminAuditLogs"));
  batch.set(auditRef, {
    actorId: state.user.uid,
    action: "claim_review_fallback",
    targetCollection: "claims",
    targetId: claimId,
    details: {
      beforeStatus: previousClaimStatus,
      afterStatus: status,
      itemId,
      itemStatusAfter: itemStatusAfter || null,
    },
    createdAt: serverTimestamp(),
  });

  await batch.commit();
}

async function moderateItem(itemId, action) {
  if (!state.user) throw new Error("Not authenticated.");
  const normalizedAction = text(action).toLowerCase();
  if (!["delete", "restore", "resolve", "reopen"].includes(normalizedAction)) {
    throw new Error("Invalid item action.");
  }

  const itemRef = doc(db, "items", itemId);
  const itemSnap = await getDoc(itemRef);
  if (!itemSnap.exists()) throw new Error("Item not found.");
  const item = itemSnap.data() || {};

  const beforeStatus = text(item.status).toLowerCase() || "open";
  const itemType = text(item.type).toLowerCase();
  const fallbackOpenStatus = itemType === "lost" ? "open" : "matched";
  const previousForRestore = text(item.adminPreviousStatus).toLowerCase() || fallbackOpenStatus;

  let afterStatus = beforeStatus;
  const patch = {
    updatedAt: serverTimestamp(),
    updatedByAdmin: state.user.uid,
  };

  if (normalizedAction === "delete") {
    if (beforeStatus === "deleted") return;
    afterStatus = "deleted";
    patch.status = "deleted";
    patch.deletedAt = serverTimestamp();
    patch.deletedBy = state.user.uid;
    patch.adminPreviousStatus =
      beforeStatus && beforeStatus !== "deleted" ? beforeStatus : fallbackOpenStatus;
  }

  if (normalizedAction === "restore") {
    if (beforeStatus !== "deleted") return;
    afterStatus = previousForRestore;
    patch.status = afterStatus;
    patch.deletedAt = null;
    patch.deletedBy = null;
  }

  if (normalizedAction === "resolve") {
    if (beforeStatus === "resolved" || beforeStatus === "deleted") return;
    afterStatus = "resolved";
    patch.status = "resolved";
    patch.resolvedAt = serverTimestamp();
    patch.resolvedBy = state.user.uid;
    patch.pendingClaimId = null;
    patch.pendingClaimantId = null;
    patch.pendingAt = null;
    patch.adminPreviousStatus = beforeStatus || fallbackOpenStatus;
  }

  if (normalizedAction === "reopen") {
    if (beforeStatus !== "resolved") return;
    afterStatus = previousForRestore;
    patch.status = afterStatus;
  }

  if (afterStatus === beforeStatus) return;

  await updateDoc(itemRef, patch);
  await addDoc(collection(db, "adminAuditLogs"), {
    actorId: state.user.uid,
    action: "item_status_change",
    targetCollection: "items",
    targetId: itemId,
    details: {
      adminAction: normalizedAction,
      beforeStatus,
      afterStatus,
    },
    createdAt: serverTimestamp(),
  });
}

async function moderateUser(userId, action) {
  if (!state.user) throw new Error("Not authenticated.");
  const normalizedAction = text(action).toLowerCase();
  if (!["suspend", "activate", "flag", "unflag"].includes(normalizedAction)) {
    throw new Error("Invalid user action.");
  }

  if (normalizedAction === "suspend" && userId === text(state.user.uid)) {
    throw new Error("You cannot suspend your own account.");
  }

  const userRef = doc(db, "users", userId);
  const userSnap = await getDoc(userRef);
  if (!userSnap.exists()) throw new Error("User not found.");
  const before = userSnap.data() || {};

  const beforeStatus = text(before.status) || "active";
  const beforeSuspicious = before.suspicious === true;
  const patch = {
    moderatedAt: serverTimestamp(),
    moderatedBy: state.user.uid,
  };

  if (normalizedAction === "suspend") {
    if (text(beforeStatus).toLowerCase() === "suspended") return;
    patch.status = "suspended";
  }
  if (normalizedAction === "activate") {
    if (text(beforeStatus).toLowerCase() === "active") return;
    patch.status = "active";
  }
  if (normalizedAction === "flag") {
    if (beforeSuspicious) return;
    patch.suspicious = true;
    patch.suspiciousReasons = ["manual_admin_flag"];
  }
  if (normalizedAction === "unflag") {
    if (!beforeSuspicious) return;
    patch.suspicious = false;
    patch.suspiciousReasons = [];
  }

  await updateDoc(userRef, patch);
  await addDoc(collection(db, "adminAuditLogs"), {
    actorId: state.user.uid,
    action: "user_moderation",
    targetCollection: "users",
    targetId: userId,
    details: {
      adminAction: normalizedAction,
      beforeStatus,
      afterStatus: patch.status || beforeStatus,
      beforeSuspicious,
      afterSuspicious: patch.suspicious ?? beforeSuspicious,
    },
    createdAt: serverTimestamp(),
  });
}

async function loadRecentItems() {
  const itemsSnap = await getDocs(
    query(collection(db, "items"), orderBy("createdAt", "desc"), limit(20))
  );
  const rows = itemsSnap.docs.map((d) => ({ id: d.id, ...d.data() }));

  if (rows.length === 0) {
    ui.itemsBody.innerHTML =
      '<tr><td colspan="5" class="empty-cell">No items found.</td></tr>';
    return;
  }

  const reporterIds = unique(
    rows
      .map((item) => text(item.reporterId) || text(item.userId))
      .filter(Boolean)
  );
  const users = await fetchMap("users", reporterIds);

  ui.itemsBody.innerHTML = "";
  for (const item of rows) {
    const status = text(item.status).toLowerCase() || "open";
    const type = text(item.type).toLowerCase() || "-";
    const reporterId = text(item.reporterId) || text(item.userId);
    const reporter = users.get(reporterId);
    const toggleDeleteAction = status === "deleted" ? "restore" : "delete";
    const toggleDeleteLabel = status === "deleted" ? "Restore" : "Delete";
    const secondaryAction = status === "resolved" ? "reopen" : "resolve";
    const secondaryLabel = status === "resolved" ? "Reopen" : "Resolve";
    const secondaryDisabled = status === "deleted" ? "disabled" : "";

    const tr = document.createElement("tr");
    tr.innerHTML = `
      <td>${escapeHtml(itemTitle(item, item.id))}</td>
      <td>${escapeHtml(type)}</td>
      <td><span class="status-chip ${statusClass(status)}">${escapeHtml(status)}</span></td>
      <td>${escapeHtml(userLabel(reporter, reporterId))}</td>
      <td>
        <div class="action-row">
          <button
            class="btn btn-warning btn-small"
            data-item-action="${escapeAttr(toggleDeleteAction)}"
            data-item-id="${escapeAttr(item.id)}"
          >
            ${escapeHtml(toggleDeleteLabel)}
          </button>
          <button
            class="btn btn-secondary btn-small"
            data-item-action="${escapeAttr(secondaryAction)}"
            data-item-id="${escapeAttr(item.id)}"
            ${secondaryDisabled}
          >
            ${escapeHtml(secondaryLabel)}
          </button>
        </div>
      </td>
    `;
    ui.itemsBody.appendChild(tr);
  }

  ui.itemsBody.querySelectorAll("button[data-item-action]").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const itemId = text(btn.getAttribute("data-item-id"));
      const action = text(btn.getAttribute("data-item-action"));
      if (!itemId || !action) return;

      const confirmation = window.confirm(`Apply "${action}" on item ${itemId}?`);
      if (!confirmation) return;

      btn.disabled = true;
      try {
        await moderateItem(itemId, action);
        toast(`Item updated: ${action}`);
        await refreshDashboard({ showToast: false, includeStatistics: true });
      } catch (error) {
        toast(`Item action failed: ${error.message || error}`, true);
      } finally {
        btn.disabled = false;
      }
    });
  });
}

async function loadUsers() {
  const usersSnap = await getDocs(query(collection(db, "users"), limit(20)));
  const users = usersSnap.docs.map((d) => ({ id: d.id, ...d.data() }));
  users.sort((a, b) => toMillis(b.createdAt) - toMillis(a.createdAt));

  if (users.length === 0) {
    ui.usersBody.innerHTML =
      '<tr><td colspan="5" class="empty-cell">No user records.</td></tr>';
    return;
  }

  ui.usersBody.innerHTML = "";
  for (const user of users) {
    const role = text(user.role) || "user";
    const status = text(user.status) || "active";
    const trust = Number(user.trustScore || 0);
    const isSuspicious = user.suspicious === true;
    const suspendAction = text(status).toLowerCase() === "suspended" ? "activate" : "suspend";
    const suspendLabel = suspendAction === "activate" ? "Activate" : "Suspend";
    const flagAction = isSuspicious ? "unflag" : "flag";
    const flagLabel = isSuspicious ? "Clear Flag" : "Flag";
    const isSelf = text(user.id) === text(state.user?.uid);

    const tr = document.createElement("tr");
    tr.innerHTML = `
      <td>
        ${escapeHtml(user.name || user.email || user.id)}
        ${isSuspicious ? '<span class="pill" style="margin-left:6px">Suspicious</span>' : ""}
      </td>
      <td>${escapeHtml(role)}</td>
      <td>${escapeHtml(String(trust))}</td>
      <td>${escapeHtml(status)}</td>
      <td>
        <div class="action-row">
          <button
            class="btn btn-warning btn-small"
            data-user-action="${escapeAttr(suspendAction)}"
            data-user-id="${escapeAttr(user.id)}"
            ${isSelf && suspendAction === "suspend" ? "disabled" : ""}
          >
            ${escapeHtml(suspendLabel)}
          </button>
          <button
            class="btn btn-secondary btn-small"
            data-user-action="${escapeAttr(flagAction)}"
            data-user-id="${escapeAttr(user.id)}"
          >
            ${escapeHtml(flagLabel)}
          </button>
        </div>
      </td>
    `;
    ui.usersBody.appendChild(tr);
  }

  ui.usersBody.querySelectorAll("button[data-user-action]").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const userId = text(btn.getAttribute("data-user-id"));
      const action = text(btn.getAttribute("data-user-action"));
      if (!userId || !action) return;

      const confirmation = window.confirm(`Apply "${action}" on user ${userId}?`);
      if (!confirmation) return;

      btn.disabled = true;
      try {
        await moderateUser(userId, action);
        toast(`User updated: ${action}`);
        await refreshDashboard({ showToast: false, includeStatistics: true, includeRoleManager: true });
      } catch (error) {
        toast(`User action failed: ${error.message || error}`, true);
      } finally {
        btn.disabled = false;
      }
    });
  });
}

async function loadRoleManagerUsers() {
  const usersSnap = await getDocs(query(collection(db, "users"), limit(250)));
  const users = usersSnap.docs.map((d) => ({ id: d.id, ...d.data() }));
  users.sort((a, b) => {
    const aRole = text(a.role).toLowerCase();
    const bRole = text(b.role).toLowerCase();
    if (aRole !== bRole) return aRole === "admin" ? -1 : 1;
    return toMillis(b.createdAt) - toMillis(a.createdAt);
  });

  state.roleManagerUsersCache = users;
  const existingIds = new Set(users.map((u) => text(u.id)));
  for (const selectedId of [...state.selectedRoleUserIds]) {
    if (!existingIds.has(selectedId)) state.selectedRoleUserIds.delete(selectedId);
  }
  renderRoleManagerRows(ui.roleSearchInput.value);
}

function renderRoleManagerRows(searchQuery = "") {
  const rows = getFilteredRoleManagerUsers(searchQuery);

  ui.roleManagerCount.textContent = `${rows.length} users`;

  if (rows.length === 0) {
    ui.roleUsersBody.innerHTML =
      '<tr><td colspan="6" class="empty-cell">No users match this filter.</td></tr>';
    ui.roleSelectAll.checked = false;
    ui.roleSelectAll.indeterminate = false;
    updateRoleSelectionSummary(rows);
    return;
  }

  ui.roleUsersBody.innerHTML = "";
  for (const user of rows) {
    const uid = text(user.id);
    const role = text(user.role).toLowerCase() || "user";
    const status = text(user.status) || "active";
    const isSelf = uid === text(state.user?.uid);
    const roleLabel = role === "admin" ? "admin" : "user";
    const canPromote = roleLabel !== "admin";
    const canDemote = roleLabel === "admin" && !isSelf;

    const tr = document.createElement("tr");
    tr.innerHTML = `
      <td>
        <input
          type="checkbox"
          data-role-select="row"
          data-user-id="${escapeAttr(uid)}"
          ${state.selectedRoleUserIds.has(uid) ? "checked" : ""}
        />
      </td>
      <td>${escapeHtml(text(user.name) || uid)}</td>
      <td>${escapeHtml(text(user.email) || "-")}</td>
      <td><span class="status-chip ${roleChipClass(roleLabel)}">${escapeHtml(roleLabel)}</span></td>
      <td>${escapeHtml(status)}</td>
      <td>
        <div class="action-row">
          <button
            class="btn btn-primary btn-small"
            data-role-action="promote"
            data-user-id="${escapeAttr(uid)}"
            ${canPromote ? "" : "disabled"}
          >
            Make Admin
          </button>
          <button
            class="btn btn-warning btn-small"
            data-role-action="demote"
            data-user-id="${escapeAttr(uid)}"
            ${canDemote ? "" : "disabled"}
          >
            Make User
          </button>
        </div>
      </td>
    `;
    ui.roleUsersBody.appendChild(tr);
  }

  ui.roleUsersBody.querySelectorAll("input[data-role-select='row']").forEach((input) => {
    input.addEventListener("change", () => {
      const userId = text(input.getAttribute("data-user-id"));
      if (!userId) return;
      if (input.checked) {
        state.selectedRoleUserIds.add(userId);
      } else {
        state.selectedRoleUserIds.delete(userId);
      }
      updateRoleSelectionSummary(rows);
    });
  });

  ui.roleUsersBody.querySelectorAll("button[data-role-action]").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const userId = btn.getAttribute("data-user-id");
      const action = btn.getAttribute("data-role-action");
      if (!userId || !action) return;

      const nextRole = action === "promote" ? "admin" : "user";
      btn.disabled = true;

      try {
        await updateUserRole(userId, nextRole);
        toast(`Role updated to ${nextRole}`);
        await refreshDashboard({ showToast: false, includeStatistics: true, includeRoleManager: true });
      } catch (error) {
        toast(`Role update failed: ${error.message || error}`, true);
      } finally {
        btn.disabled = false;
      }
    });
  });

  updateRoleSelectionSummary(rows);
}

function getFilteredRoleManagerUsers(searchQuery = "") {
  const queryText = text(searchQuery).toLowerCase();
  return state.roleManagerUsersCache.filter((user) => {
    if (!queryText) return true;
    const candidate = [
      text(user.id),
      text(user.name),
      text(user.email),
      text(user.role),
      text(user.status),
    ]
      .join(" ")
      .toLowerCase();
    return candidate.includes(queryText);
  });
}

function updateRoleSelectionSummary(visibleRows) {
  const totalSelected = state.selectedRoleUserIds.size;
  const visibleSelected = visibleRows.filter((row) => state.selectedRoleUserIds.has(text(row.id))).length;
  ui.roleSelectedCount.textContent = `${totalSelected} selected`;

  const allVisibleSelected = visibleRows.length > 0 && visibleSelected === visibleRows.length;
  const someVisibleSelected = visibleSelected > 0 && !allVisibleSelected;
  ui.roleSelectAll.checked = allVisibleSelected;
  ui.roleSelectAll.indeterminate = someVisibleSelected;

  const hasSelection = totalSelected > 0;
  ui.bulkPromoteBtn.disabled = !hasSelection;
  ui.bulkDemoteBtn.disabled = !hasSelection;
  ui.bulkClearBtn.disabled = !hasSelection;
}

async function bulkChangeRoles(targetRole) {
  if (!state.user) throw new Error("Not authenticated.");

  const normalizedRole = text(targetRole).toLowerCase() === "admin" ? "admin" : "user";
  const selected = state.roleManagerUsersCache.filter((user) =>
    state.selectedRoleUserIds.has(text(user.id))
  );
  if (selected.length === 0) {
    throw new Error("No users selected.");
  }

  if (normalizedRole === "user" && selected.some((u) => text(u.id) === text(state.user.uid))) {
    throw new Error("You cannot demote your own admin account in bulk action.");
  }

  const affected = selected.filter(
    (user) => (text(user.role).toLowerCase() || "user") !== normalizedRole
  );
  if (affected.length === 0) {
    toast("Selected users already have that role.");
    return;
  }

  const confirmation = window.confirm(
    `Change role to "${normalizedRole}" for ${affected.length} user(s)?`
  );
  if (!confirmation) return;

  const beforeRoles = {};
  const batch = writeBatch(db);
  for (const user of affected) {
    const uid = text(user.id);
    const prevRole = text(user.role).toLowerCase() || "user";
    beforeRoles[uid] = prevRole;
    batch.update(doc(db, "users", uid), {
      role: normalizedRole,
      roleUpdatedAt: serverTimestamp(),
      roleUpdatedBy: state.user.uid,
    });
  }

  await batch.commit();

  await addDoc(collection(db, "adminAuditLogs"), {
    actorId: state.user.uid,
    action: "bulk_role_change",
    targetCollection: "users",
    targetId: "multiple",
    details: {
      afterRole: normalizedRole,
      affectedUserIds: Object.keys(beforeRoles),
      beforeRoles,
      changedCount: Object.keys(beforeRoles).length,
    },
    createdAt: serverTimestamp(),
  });

  state.selectedRoleUserIds.clear();
}

async function rollbackLastBulkRoleChange() {
  if (!state.user) throw new Error("Not authenticated.");

  const logsSnap = await getDocs(
    query(collection(db, "adminAuditLogs"), orderBy("createdAt", "desc"), limit(60))
  );
  const logs = logsSnap.docs.map((d) => ({ id: d.id, ...d.data() }));
  const source = logs.find((log) => text(log.action) === "bulk_role_change");

  if (!source) {
    throw new Error("No bulk role change log found.");
  }

  const beforeRoles = source.details?.beforeRoles || {};
  const userIds = Object.keys(beforeRoles);
  if (userIds.length === 0) {
    throw new Error("Rollback data is missing in the latest bulk log.");
  }

  if (
    userIds.includes(text(state.user.uid)) &&
    text(beforeRoles[text(state.user.uid)]).toLowerCase() !== "admin"
  ) {
    throw new Error("Rollback would demote your own account. Use another admin account.");
  }

  const confirmation = window.confirm(
    `Rollback latest bulk role change for ${userIds.length} user(s)?`
  );
  if (!confirmation) return;

  const batch = writeBatch(db);
  for (const uid of userIds) {
    const prevRole = text(beforeRoles[uid]).toLowerCase() === "admin" ? "admin" : "user";
    batch.update(doc(db, "users", uid), {
      role: prevRole,
      roleUpdatedAt: serverTimestamp(),
      roleUpdatedBy: state.user.uid,
    });
  }
  await batch.commit();

  await addDoc(collection(db, "adminAuditLogs"), {
    actorId: state.user.uid,
    action: "bulk_role_rollback",
    targetCollection: "adminAuditLogs",
    targetId: source.id,
    details: {
      sourceActionId: source.id,
      restoredUserIds: userIds,
      restoredCount: userIds.length,
    },
    createdAt: serverTimestamp(),
  });

  state.selectedRoleUserIds.clear();
}

async function updateUserRole(userId, nextRole) {
  if (!state.user) throw new Error("Not authenticated.");
  const normalizedRole = text(nextRole).toLowerCase() === "admin" ? "admin" : "user";

  if (normalizedRole === "user" && userId === text(state.user.uid)) {
    throw new Error("You cannot demote your own admin account.");
  }

  const userRef = doc(db, "users", userId);
  const before = await getDoc(userRef);
  if (!before.exists()) throw new Error("Target user not found.");
  const prevRole = text(before.data().role).toLowerCase() || "user";
  if (prevRole === normalizedRole) return;

  await updateDoc(userRef, {
    role: normalizedRole,
    roleUpdatedAt: serverTimestamp(),
    roleUpdatedBy: state.user.uid,
  });

  await addDoc(collection(db, "adminAuditLogs"), {
    actorId: state.user.uid,
    action: "user_role_change",
    targetCollection: "users",
    targetId: userId,
    details: {
      beforeRole: prevRole,
      afterRole: normalizedRole,
    },
    createdAt: serverTimestamp(),
  });
}

async function loadAuditTrail() {
  const logsSnap = await getDocs(
    query(collection(db, "adminAuditLogs"), orderBy("createdAt", "desc"), limit(30))
  );
  const logs = logsSnap.docs.map((d) => ({ id: d.id, ...d.data() }));

  if (logs.length === 0) {
    ui.auditBody.innerHTML =
      '<tr><td colspan="5" class="empty-cell">No admin actions logged yet.</td></tr>';
    return;
  }

  const actorIds = unique(logs.map((log) => text(log.actorId)).filter(Boolean));
  const actors = await fetchMap("users", actorIds);

  ui.auditBody.innerHTML = "";
  for (const log of logs) {
    const actor = actors.get(text(log.actorId));
    const detailsText = log.details ? JSON.stringify(log.details) : "{}";
    const tr = document.createElement("tr");
    tr.innerHTML = `
      <td>${escapeHtml(timeAgo(log.createdAt))}</td>
      <td>${escapeHtml(text(log.action) || "-")}</td>
      <td>${escapeHtml(userLabel(actor, log.actorId))}</td>
      <td>${escapeHtml(`${text(log.targetCollection)}/${text(log.targetId)}`)}</td>
      <td>${escapeHtml(detailsText)}</td>
    `;
    ui.auditBody.appendChild(tr);
  }
}

async function getUserProfile(uid) {
  const snap = await getDoc(doc(db, "users", uid));
  if (!snap.exists()) return null;
  return snap.data();
}

async function fetchMap(collectionName, ids) {
  const map = new Map();
  await Promise.all(
    ids.map(async (id) => {
      const snap = await getDoc(doc(db, collectionName, id));
      if (snap.exists()) map.set(id, snap.data());
    })
  );
  return map;
}

function renderSystemHealth() {
  if (!ui.hErrorRate || !ui.hPendingModeration || !ui.hLastRefresh || !ui.hHealthStatus) return;

  const pendingClaims = safeCount(state.systemHealth.pendingClaims);
  const suspiciousUsers = safeCount(state.systemHealth.suspiciousUsers);
  const approvedClaims = safeCount(state.systemHealth.approvedClaims);
  const rejectedClaims = safeCount(state.systemHealth.rejectedClaims);

  const reviewedTotal = approvedClaims + rejectedClaims;
  const errorRate = reviewedTotal > 0 ? (rejectedClaims / reviewedTotal) * 100 : 0;
  const pendingModeration = pendingClaims + suspiciousUsers;
  const lastRefreshDate = state.systemHealth.lastRefreshAt
    ? state.systemHealth.lastRefreshAt instanceof Date
      ? state.systemHealth.lastRefreshAt
      : toDate(state.systemHealth.lastRefreshAt)
    : null;
  const refreshAgeSec = lastRefreshDate
    ? Math.max(0, Math.floor((Date.now() - lastRefreshDate.getTime()) / 1000))
    : null;

  ui.hErrorRate.textContent = `${errorRate.toFixed(1)}%`;
  ui.hPendingModeration.textContent = String(pendingModeration);
  ui.hLastRefresh.textContent = lastRefreshDate ? formatClockTime(lastRefreshDate) : "-";

  ui.hHealthStatus.classList.remove("status-good", "status-warning", "status-critical");

  if (refreshAgeSec === null) {
    ui.hHealthStatus.textContent = "Syncing";
    ui.hHealthStatus.classList.add("status-warning");
    return;
  }

  let severity = 0;
  if (
    errorRate >= SYSTEM_HEALTH_THRESHOLDS.errorRateWarningPct ||
    pendingModeration >= SYSTEM_HEALTH_THRESHOLDS.pendingModerationWarning ||
    refreshAgeSec >= SYSTEM_HEALTH_THRESHOLDS.staleRefreshWarningSec
  ) {
    severity = 1;
  }
  if (
    errorRate >= SYSTEM_HEALTH_THRESHOLDS.errorRateCriticalPct ||
    pendingModeration >= SYSTEM_HEALTH_THRESHOLDS.pendingModerationCritical ||
    refreshAgeSec >= SYSTEM_HEALTH_THRESHOLDS.staleRefreshCriticalSec
  ) {
    severity = 2;
  }

  if (severity === 2) {
    ui.hHealthStatus.textContent = "Critical";
    ui.hHealthStatus.classList.add("status-critical");
    return;
  }
  if (severity === 1) {
    ui.hHealthStatus.textContent = "Warning";
    ui.hHealthStatus.classList.add("status-warning");
    return;
  }
  ui.hHealthStatus.textContent = "Healthy";
  ui.hHealthStatus.classList.add("status-good");
}

function formatClockTime(input) {
  const date = input instanceof Date ? input : toDate(input);
  if (!date) return "-";
  return new Intl.DateTimeFormat(undefined, {
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).format(date);
}

async function exportUsersCsv() {
  try {
    const rows = await fetchCollectionRows("users", 5000);
    const normalized = rows.map((user) => ({
      id: user.id,
      name: text(user.name),
      email: text(user.email),
      role: text(user.role) || "user",
      status: text(user.status) || "active",
      trustScore: Number(user.trustScore || 0),
      suspicious: user.suspicious === true,
      createdAt: toIsoString(user.createdAt),
      roleUpdatedAt: toIsoString(user.roleUpdatedAt),
      moderatedAt: toIsoString(user.moderatedAt),
    }));
    downloadCsv(
      `users_${csvFileStamp()}.csv`,
      [
        "id",
        "name",
        "email",
        "role",
        "status",
        "trustScore",
        "suspicious",
        "createdAt",
        "roleUpdatedAt",
        "moderatedAt",
      ],
      normalized
    );
    toast(`Users CSV exported (${normalized.length})`);
  } catch (error) {
    toast(`Users export failed: ${error.message || error}`, true);
  }
}

async function exportItemsCsv() {
  try {
    const rows = await fetchCollectionRows("items", 5000);
    const normalized = rows.map((item) => ({
      id: item.id,
      title: text(item.title),
      category: text(item.category),
      type: text(item.type),
      status: text(item.status),
      reporterId: text(item.reporterId) || text(item.userId),
      locationLabel: text(item.locationLabel) || text(item.publicLocationName),
      pendingClaimId: text(item.pendingClaimId),
      pendingClaimantId: text(item.pendingClaimantId),
      createdAt: toIsoString(item.createdAt),
      resolvedAt: toIsoString(item.resolvedAt),
      deletedAt: toIsoString(item.deletedAt),
    }));
    downloadCsv(
      `items_${csvFileStamp()}.csv`,
      [
        "id",
        "title",
        "category",
        "type",
        "status",
        "reporterId",
        "locationLabel",
        "pendingClaimId",
        "pendingClaimantId",
        "createdAt",
        "resolvedAt",
        "deletedAt",
      ],
      normalized
    );
    toast(`Items CSV exported (${normalized.length})`);
  } catch (error) {
    toast(`Items export failed: ${error.message || error}`, true);
  }
}

async function exportClaimsCsv() {
  try {
    const rows = await fetchCollectionRows("claims", 5000);
    const normalized = rows.map((claim) => ({
      id: claim.id,
      itemId: text(claim.itemId),
      claimantId: text(claim.claimantId),
      finderId: text(claim.finderId),
      status: text(claim.status),
      chatId: text(claim.chatId),
      verificationAnswers: claim.verificationAnswers || {},
      createdAt: toIsoString(claim.createdAt),
      reviewedAt: toIsoString(claim.reviewedAt),
      reviewedBy: text(claim.reviewedBy),
    }));
    downloadCsv(
      `claims_${csvFileStamp()}.csv`,
      [
        "id",
        "itemId",
        "claimantId",
        "finderId",
        "status",
        "chatId",
        "verificationAnswers",
        "createdAt",
        "reviewedAt",
        "reviewedBy",
      ],
      normalized
    );
    toast(`Claims CSV exported (${normalized.length})`);
  } catch (error) {
    toast(`Claims export failed: ${error.message || error}`, true);
  }
}

async function exportAuditCsv() {
  try {
    const rows = await fetchCollectionRows("adminAuditLogs", 5000);
    const normalized = rows.map((log) => ({
      id: log.id,
      createdAt: toIsoString(log.createdAt),
      actorId: text(log.actorId),
      action: text(log.action),
      targetCollection: text(log.targetCollection),
      targetId: text(log.targetId),
      details: log.details || {},
    }));
    downloadCsv(
      `audit_${csvFileStamp()}.csv`,
      ["id", "createdAt", "actorId", "action", "targetCollection", "targetId", "details"],
      normalized
    );
    toast(`Audit CSV exported (${normalized.length})`);
  } catch (error) {
    toast(`Audit export failed: ${error.message || error}`, true);
  }
}

async function fetchCollectionRows(collectionName, rowLimit = 2000) {
  const snap = await getDocs(query(collection(db, collectionName), limit(rowLimit)));
  return snap.docs.map((docSnap) => ({ id: docSnap.id, ...docSnap.data() }));
}

function downloadCsv(filename, columns, rows) {
  const safeRows = Array.isArray(rows) ? rows : [];
  const header = columns.map((column) => csvEscape(column)).join(",");
  const lines = safeRows.map((row) =>
    columns.map((column) => csvEscape(normalizeCsvValue(row[column]))).join(",")
  );
  const csv = [header, ...lines].join("\r\n");

  const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}

function normalizeCsvValue(value) {
  if (value === null || value === undefined) return "";
  if (typeof value === "object") return JSON.stringify(value);
  return String(value);
}

function csvEscape(value) {
  const raw = String(value ?? "");
  if (!/[",\r\n]/.test(raw)) return raw;
  return `"${raw.replaceAll('"', '""')}"`;
}

function csvFileStamp() {
  return new Date().toISOString().replaceAll("-", "").replaceAll(":", "").replace("T", "_").slice(0, 15);
}

function toDate(value) {
  if (!value) return null;
  if (typeof value.toDate === "function") {
    const fromTimestamp = value.toDate();
    return Number.isNaN(fromTimestamp.getTime()) ? null : fromTimestamp;
  }
  if (value instanceof Date) {
    return Number.isNaN(value.getTime()) ? null : value;
  }
  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

function toIsoString(value) {
  const date = toDate(value);
  return date ? date.toISOString() : "";
}

function utcDayKey(date) {
  if (!date) return "";
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, "0")}-${String(
    date.getUTCDate()
  ).padStart(2, "0")}`;
}

function getLastUtcDayKeys(days) {
  const total = Math.max(1, Number(days || 0));
  const now = new Date();
  const end = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
  const keys = [];
  for (let offset = total - 1; offset >= 0; offset -= 1) {
    const day = new Date(end);
    day.setUTCDate(end.getUTCDate() - offset);
    keys.push(utcDayKey(day));
  }
  return keys;
}

function prettyDay(dayKey) {
  const date = toDate(`${dayKey}T00:00:00Z`);
  if (!date) return dayKey;
  return new Intl.DateTimeFormat(undefined, {
    weekday: "short",
    month: "short",
    day: "numeric",
  }).format(date);
}

function computeClaimStats(claims) {
  let pendingClaims = 0;
  let approvedClaims = 0;
  let rejectedClaims = 0;
  let reviewedCount = 0;
  let totalReviewHours = 0;

  for (const claim of claims || []) {
    const status = text(claim?.status).toLowerCase();
    if (status === "finder_confirmed") pendingClaims += 1;
    if (status === "admin_approved") approvedClaims += 1;
    if (status === "rejected" || status === "locked") rejectedClaims += 1;

    if (status !== "admin_approved" && status !== "rejected") continue;
    const createdMillis = toMillis(claim?.createdAt);
    const reviewedMillis = toMillis(claim?.reviewedAt);
    if (!createdMillis || !reviewedMillis || reviewedMillis < createdMillis) continue;
    reviewedCount += 1;
    totalReviewHours += (reviewedMillis - createdMillis) / (1000 * 60 * 60);
  }

  return {
    pendingClaims,
    approvedClaims,
    rejectedClaims,
    avgReviewTimeHours: reviewedCount > 0 ? totalReviewHours / reviewedCount : 0,
  };
}

function showLogin() {
  ui.loginSection.classList.remove("hidden");
  ui.adminSection.classList.add("hidden");
  ui.unauthorizedSection.classList.add("hidden");
}

function showAdmin() {
  ui.loginSection.classList.add("hidden");
  ui.unauthorizedSection.classList.add("hidden");
  ui.adminSection.classList.remove("hidden");
}

function setAuthError(message) {
  if (!message) {
    ui.authError.textContent = "";
    ui.authError.classList.add("hidden");
    return;
  }
  ui.authError.textContent = message;
  ui.authError.classList.remove("hidden");
}

function toast(message, isError = false) {
  ui.toast.textContent = message;
  ui.toast.classList.remove("hidden");
  ui.toast.style.borderColor = isError ? "#f09393" : "#355a84";
  ui.toast.style.color = isError ? "#ffd8d8" : "#edf4ff";
  window.clearTimeout(toast._timer);
  toast._timer = window.setTimeout(() => {
    ui.toast.classList.add("hidden");
  }, 2300);
}

function itemTitle(item, fallback) {
  if (!item) return fallback || "Unknown item";
  return text(item.title) || text(item.category) || fallback || "Unknown item";
}

function userLabel(user, fallback) {
  if (!user) return fallback || "Unknown";
  return text(user.name) || text(user.email) || fallback || "Unknown";
}

function statusClass(status) {
  const value = text(status).toLowerCase();
  if (
    [
      "open",
      "pending",
      "matched",
      "resolved",
      "recovered",
      "deleted",
      "rejected",
      "verified",
      "finder_confirmed",
      "admin_approved",
      "locked",
    ].includes(value)
  ) {
    return `status-${value}`;
  }
  return "status-open";
}

function roleChipClass(role) {
  return text(role).toLowerCase() === "admin" ? "role-admin" : "role-user";
}

function value(input) {
  if (input === null || input === undefined) return "-";
  return String(input);
}

function safeCount(input) {
  const numeric = Number(input);
  if (!Number.isFinite(numeric)) return 0;
  if (numeric < 0) return 0;
  return Math.round(numeric);
}

function text(input) {
  return String(input ?? "").trim();
}

function toMillis(value) {
  if (!value) return 0;
  if (typeof value.toDate === "function") return value.toDate().getTime();
  if (value instanceof Date) return value.getTime();
  const parsed = Date.parse(value);
  return Number.isNaN(parsed) ? 0 : parsed;
}

function timeAgo(value) {
  const millis = toMillis(value);
  if (!millis) return "now";
  const delta = Date.now() - millis;
  const minutes = Math.floor(delta / 60000);
  if (minutes < 1) return "now";
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} hr ago`;
  const days = Math.floor(hours / 24);
  return `${days} d ago`;
}

function unique(values) {
  return [...new Set(values)];
}

function escapeHtml(value) {
  return text(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

function escapeAttr(value) {
  return escapeHtml(value);
}
