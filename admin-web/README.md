# FoundIt Admin Web

Standalone admin portal that uses the same Firebase project/database as the mobile app.

## What this portal does

- Admin login gate (checks `users/{uid}.role == "admin"`)
- Optional admin custom-claim support (`role=admin` / `admin=true`) when Cloud Functions are deployed
- Metrics cards (users, lost/found, matched, resolved, suspicious)
- Pending claims review (`approve` / `reject`)
- Real-time auto-refresh when claims/items/users/audit logs change
- Admin audit trail table (`adminAuditLogs`)
- Admin Role Manager (`users/{uid}.role`) with promote/demote actions
  - Bulk select + bulk promote/demote
  - Rollback from latest bulk change audit log
- Recent items table
- Recent accounts table

## Run locally

You can serve the folder with any static web server:

```bash
cd admin-web
python -m http.server 8080
```

Then open `http://localhost:8080`.

## Deploy backend + hosting

From project root:

```bash
firebase deploy --only hosting
```

This deploys `admin-web` as configured in `firebase.json`.

If you are on Spark plan, this is enough for admin web + Firestore role-based access.
Deploy functions only if/when you upgrade to Blaze:

```bash
firebase deploy --only functions
```

## Admin access requirements

1. User must exist in Firebase Auth.
2. User document must exist at `users/{uid}`.
3. Set `role: "admin"` in that document.

Example Firestore user fields:

```json
{
  "name": "Ops Admin",
  "email": "admin@yourdomain.com",
  "role": "admin",
  "status": "active",
  "trustScore": 0
}
```

## Notes

- The portal calls Cloud Function `getAdminAnalytics` when available.
- If that callable is unavailable, metrics fall back to direct Firestore queries.
- Claim review uses callable `adminReviewClaim`.
- Cloud Function `refreshMyRoleClaims` syncs token claims from `users/{uid}.role`.
- Cloud Functions automatically sync custom claims on user role create/update.
- On Spark plan (no deployed functions), admin review and audit still work via direct Firestore fallback.
