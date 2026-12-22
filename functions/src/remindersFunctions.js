/**
 * ServNex Complete Reminder Module Cloud Functions
 *
 * Implements backend validation, access control (Admin role + Platinum / Active Free Trial),
 * 6 main reminder categories with category-specific validation, custom multi-schedule notifications,
 * audit history tracking, and scheduled In-App/FCM + Organization Email delivery.
 */

"use strict";

const crypto = require("crypto");
const functions = require("firebase-functions/v1");
const {HttpsError} = functions.https;
const admin = require("firebase-admin");

if (!admin.apps.length) {
    admin.initializeApp();
}

const db = admin.firestore();

const CATEGORY_CONFIG = {
    software_renewal: {
        label: "Software Renewal",
        requiresStartDate: true,
        subcategories: [
            "Antivirus / Endpoint Security",
            "Operating System License",
            "Accounting / Billing Software",
            "CRM / ERP Software",
            "Office / Productivity Software",
            "Backup / Cloud Storage Subscription",
            "Design / Engineering Software",
            "Remote Access / Monitoring Software",
            "Other Software",
        ],
    },
    amc_renewal: {
        label: "AMC Renewal",
        requiresStartDate: true,
        requiresEquipmentCovered: true,
        subcategories: [
            "CCTV AMC",
            "Computer / Laptop AMC",
            "Server AMC",
            "Printer / Scanner AMC",
            "Networking / Wi-Fi AMC",
            "Biometric / Access Control AMC",
            "UPS / Power Backup AMC",
            "Fire Alarm / Safety System AMC",
            "Other Equipment AMC",
        ],
    },
    service_renewal: {
        label: "Service Renewal",
        requiresStartDate: true,
        subcategories: [
            "IT Support Contract",
            "Network / Wi-Fi Support",
            "Cloud Hosting / Server Support",
            "Website / Domain Management Service",
            "Software Support Contract",
            "Security System Maintenance",
            "Data Backup / Recovery Service",
            "Managed Service Agreement",
            "Other Recurring Service",
        ],
    },
    license_renewal: {
        label: "License Renewal",
        requiresStartDate: false,
        subcategories: [
            "Device / Product License",
            "Network Equipment License",
            "Security / Surveillance License",
            "Business / Trade License",
            "Professional / Technical License",
            "User / Access License",
            "Other License",
        ],
    },
    certificate_renewal: {
        label: "Certificate Renewal",
        requiresStartDate: false,
        subcategories: [
            "SSL / TLS Certificate",
            "Domain Validation Certificate",
            "Code Signing Certificate",
            "Email Security Certificate",
            "VPN / Authentication Certificate",
            "Digital Signature Certificate",
            "Compliance / Inspection Certificate",
            "Other Certificate",
        ],
    },
    equipment_maintenance: {
        label: "Equipment Maintenance",
        requiresStartDate: false,
        subcategories: [
            "CCTV Camera / DVR / NVR Maintenance",
            "Computer / Laptop Maintenance",
            "Server Maintenance",
            "Printer / Scanner Maintenance",
            "Networking Equipment Maintenance",
            "UPS / Battery Maintenance",
            "Biometric / Access Control Maintenance",
            "Fire / Safety Equipment Maintenance",
            "Other Equipment Maintenance",
        ],
    },
};

const TERMINAL_STATUSES = new Set(["completed", "renewed", "cancelled"]);
const DEFAULT_TIMEZONE_OFFSET_MINUTES = 330; // Asia/Kolkata (IST, UTC+05:30)
const DEFAULT_TIMEZONE_NAME = "Asia/Kolkata";
const PROCESSING_LOCK_TIMEOUT_MS = 5 * 60 * 1000;
const MONTH_NAMES = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun",
    "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
];

function parseReminderSequenceNumber(id) {
    const match = /^R(\d+)$/i.exec(String(id || "").trim());
    return match ? parseInt(match[1], 10) || 0 : 0;
}

function formatSequentialReminderId(sequenceNumber) {
    const safeSeq = Math.max(1, Number(sequenceNumber) || 1);
    return `R${String(safeSeq).padStart(3, "0")}`;
}

function resolveTimezoneOffsetMinutes(val, timezoneName = "") {
    if (val !== undefined && val !== null && val !== "" && Number.isFinite(Number(val))) {
        const numeric = Number(val);
        const cleanTz = String(timezoneName || "").toLowerCase().trim();
        if (numeric === 0 && (cleanTz === "ist" || cleanTz === "asia/kolkata" || cleanTz === "asia/calcutta")) {
            return DEFAULT_TIMEZONE_OFFSET_MINUTES;
        }
        return numeric;
    }
    return DEFAULT_TIMEZONE_OFFSET_MINUTES;
}

function escapeHtml(value) {
    if (value === null || value === undefined) return "";
    return String(value)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");
}

function parseFlexibleDate(val) {
    if (!val) return null;
    if (val instanceof Date) return isNaN(val.getTime()) ? null : val;
    if (typeof val.toDate === "function") {
        const d = val.toDate();
        return isNaN(d.getTime()) ? null : d;
    }
    if (typeof val === "number") {
        const d = new Date(val);
        return isNaN(d.getTime()) ? null : d;
    }
    if (typeof val === "string") {
        const d = new Date(val);
        return isNaN(d.getTime()) ? null : d;
    }
    return null;
}

function getSubscriptionExpiryDate(subData) {
    if (!subData) return null;
    return parseFlexibleDate(subData.expiresAt) ||
        parseFlexibleDate(subData.expiryDate) ||
        parseFlexibleDate(subData.nextBillingAt);
}

function isPlanEligibleForReminders(planName) {
    if (!planName || typeof planName !== "string") return false;
    const lower = planName.toLowerCase().trim();
    return lower.includes("platinum") || lower.includes("trial");
}

function formatInTimezone(date, offsetMinutes = DEFAULT_TIMEZONE_OFFSET_MINUTES, includeTime = true) {
    const d = parseFlexibleDate(date);
    if (!d) return "N/A";
    const safeOffset = resolveTimezoneOffsetMinutes(offsetMinutes);
    const shifted = new Date(d.getTime() + safeOffset * 60000);
    const day = String(shifted.getUTCDate()).padStart(2, "0");
    const month = MONTH_NAMES[shifted.getUTCMonth()] || "";
    const year = shifted.getUTCFullYear();
    const datePart = `${day} ${month} ${year}`;
    if (!includeTime) return datePart;

    let hours = shifted.getUTCHours();
    const minutes = String(shifted.getUTCMinutes()).padStart(2, "0");
    const ampm = hours >= 12 ? "PM" : "AM";
    hours = hours % 12;
    if (hours === 0) hours = 12;
    const timePart = `${String(hours).padStart(2, "0")}:${minutes} ${ampm}`;
    return `${datePart} at ${timePart}`;
}

function endOfLocalDayUtc(date, offsetMinutes = DEFAULT_TIMEZONE_OFFSET_MINUTES) {
    const d = parseFlexibleDate(date);
    if (!d) return null;
    const safeOffset = resolveTimezoneOffsetMinutes(offsetMinutes);
    const shifted = new Date(d.getTime() + safeOffset * 60000);
    const endLocalAsUtcMs = Date.UTC(
        shifted.getUTCFullYear(),
        shifted.getUTCMonth(),
        shifted.getUTCDate(),
        23, 59, 59, 999
    );
    return new Date(endLocalAsUtcMs - safeOffset * 60000);
}

/**
 * Masks sensitive license keys so plaintext secrets are never exposed in full.
 */
function maskSensitiveKey(rawValue) {
    const val = String(rawValue || "").trim();
    if (!val) return "";
    if (val.length <= 4) return "****";
    return `${"*".repeat(Math.min(val.length - 4, 12))}${val.slice(-4)}`;
}

/**
 * Strips disallowed credential keys from arbitrary categoryDetails input.
 */
function sanitizeCategoryDetails(mainCategory, rawDetails) {
    const details = {};
    if (!rawDetails || typeof rawDetails !== "object") return details;

    const forbiddenKeys = new Set([
        "password", "passcode", "pin", "cvv", "cardnumber", "creditcard", "secret",
    ]);

    for (const [k, v] of Object.entries(rawDetails)) {
        const cleanKey = String(k).trim();
        if (!cleanKey || forbiddenKeys.has(cleanKey.toLowerCase())) continue;
        if (v === undefined || v === null) continue;

        if (cleanKey === "licenseKey" && mainCategory === "software_renewal") {
            const masked = maskSensitiveKey(v);
            if (masked) details.licenseKeyMasked = masked;
            continue;
        }
        if (typeof v === "string") {
            const trimmed = v.trim();
            if (trimmed.length > 0) details[cleanKey] = trimmed;
        } else if (typeof v === "number" || typeof v === "boolean") {
            details[cleanKey] = v;
        }
    }
    return details;
}

/**
 * Evaluates subscription eligibility for a tenant from `{tenantId}/{tenantId}/subscription`.
 */
async function checkTenantRemindersEligibility(tenantId, uid = null) {
    if (!tenantId) {
        return {
            eligible: false,
            planName: null,
            status: "none",
            expiresAt: null,
            corporateEmail: null,
            reason: "Missing organization tenant identifier.",
        };
    }

    const subColRef = db.collection(tenantId).doc(tenantId).collection("subscription");
    let subDocData = null;

    if (uid) {
        const directDoc = await subColRef.doc(uid).get();
        if (directDoc.exists) subDocData = directDoc.data();
    }

    if (!subDocData) {
        const activeSnap = await subColRef.where("status", "==", "active").limit(1).get();
        if (!activeSnap.empty) {
            subDocData = activeSnap.docs[0].data();
        } else {
            const anySnap = await subColRef.limit(5).get();
            const now = Date.now();
            for (const doc of anySnap.docs) {
                const d = doc.data();
                const exp = getSubscriptionExpiryDate(d);
                if (exp && exp.getTime() > now) {
                    subDocData = d;
                    break;
                }
            }
            if (!subDocData && !anySnap.empty) subDocData = anySnap.docs[0].data();
        }
    }

    if (!subDocData) {
        return {
            eligible: false,
            planName: null,
            status: "inactive",
            expiresAt: null,
            corporateEmail: null,
            reason: "No active subscription found. Upgrade to Platinum to unlock Reminders.",
        };
    }

    const planName = subDocData.planName || "";
    const status = String(subDocData.status || "").toLowerCase().trim();
    const expiresAt = getSubscriptionExpiryDate(subDocData);
    const now = new Date();

    const rejectedStatuses = new Set(["expired", "inactive", "cancelled", "canceled", "revoked", "suspended", "failed"]);
    const isRejectedStatus = rejectedStatuses.has(status);
    const isNotExpired = expiresAt ? expiresAt.getTime() > now.getTime() : status === "active";
    const isActive = !isRejectedStatus &&
        isNotExpired &&
        (status === "active" || status === "trial" || status === "trialing" || (status === "" && expiresAt !== null && expiresAt.getTime() > now.getTime()));

    if (!isActive) {
        const isTrialPlan = String(planName).toLowerCase().includes("trial");
        return {
            eligible: false,
            planName,
            status: isRejectedStatus && status !== "expired" ? status : "expired",
            expiresAt,
            corporateEmail: subDocData.corporateEmail || null,
            reason: isTrialPlan
                ? "Your 7-Day Free Trial has expired or is inactive. Upgrade to an active Platinum subscription to continue using Reminders."
                : "Your subscription is expired or inactive. An active Platinum subscription is required to use Reminders.",
        };
    }

    if (!isPlanEligibleForReminders(planName)) {
        return {
            eligible: false,
            planName,
            status: "active",
            expiresAt,
            corporateEmail: subDocData.corporateEmail || null,
            reason: `Reminders are not included in your current ${planName || "Standard"} plan. Upgrade to an active Platinum subscription to access Reminders.`,
        };
    }

    return {
        eligible: true,
        planName,
        status: "active",
        expiresAt,
        corporateEmail: subDocData.corporateEmail || null,
        reason: null,
    };
}

/**
 * Resolves the organization's configured email address.
 */
async function resolveOrganizationEmail(tenantId, uid = null, subscriptionCorporateEmail = null) {
    if (subscriptionCorporateEmail && String(subscriptionCorporateEmail).includes("@")) {
        return String(subscriptionCorporateEmail).trim();
    }

    try {
        const subSnap = await db.collection(tenantId).doc(tenantId)
            .collection("subscription")
            .where("status", "==", "active")
            .limit(1)
            .get();
        if (!subSnap.empty) {
            const cEmail = subSnap.docs[0].data().corporateEmail;
            if (cEmail && String(cEmail).includes("@")) return String(cEmail).trim();
        }
    } catch (_) {}

    if (uid) {
        try {
            const uDoc = await db.collection(tenantId).doc("data").collection("users").doc(uid).get();
            if (uDoc.exists && uDoc.data().email) return String(uDoc.data().email).trim();
        } catch (_) {}
    }

    try {
        const adminUsers = await db.collection(tenantId).doc("data")
            .collection("users")
            .where("role", "in", ["admin", "Admin", "Owner", "owner"])
            .limit(1)
            .get();
        if (!adminUsers.empty && adminUsers.docs[0].data().email) {
            return String(adminUsers.docs[0].data().email).trim();
        }
    } catch (_) {}

    try {
        const legacyAdmin = await db.collection(tenantId).doc("data").collection("admin").limit(1).get();
        if (!legacyAdmin.empty && legacyAdmin.docs[0].data().email) {
            return String(legacyAdmin.docs[0].data().email).trim();
        }
    } catch (_) {}

    if (uid) {
        try {
            const authUser = await admin.auth().getUser(uid);
            if (authUser.email) return authUser.email.trim();
        } catch (_) {}
    }

    return null;
}

/**
 * Verifies caller is an authenticated organization admin user for `requestedTenantId`.
 */
async function verifyAdminCaller(context, requestedTenantId) {
    if (!context.auth || !context.auth.uid) {
        throw new HttpsError("unauthenticated", "Authentication is required to access Reminders.");
    }
    if (context.auth.token?.firebase?.sign_in_provider === "anonymous") {
        throw new HttpsError("permission-denied", "Only authorized organization admin users can manage Reminders.");
    }

    const uid = context.auth.uid;
    const globalDoc = await db.collection("global_user_directory").doc(uid).get();
    const globalData = globalDoc.exists ? globalDoc.data() : null;

    const tenantId = (requestedTenantId || globalData?.tenantId || "").trim();
    if (!tenantId) {
        throw new HttpsError("invalid-argument", "Organization tenantId is required.");
    }

    if (globalData && globalData.tenantId && globalData.tenantId !== tenantId) {
        throw new HttpsError("permission-denied", "You are not authorized for this organization.");
    }

    const tenantUserDoc = await db.collection(tenantId).doc("data").collection("users").doc(uid).get();
    const tenantUserData = tenantUserDoc.exists ? tenantUserDoc.data() : null;

    if (!globalData && !tenantUserData) {
        throw new HttpsError("permission-denied", "User does not belong to this organization.");
    }

    const role = String(tenantUserData?.role || globalData?.role || "").toLowerCase().trim();
    if (role !== "admin" && role !== "owner") {
        throw new HttpsError("permission-denied", "Only authorized organization admin users can manage Reminders.");
    }

    return {
        uid,
        tenantId,
        email: tenantUserData?.email || globalData?.email || context.auth.token?.email || "",
        name: tenantUserData?.name || globalData?.name || "Admin",
    };
}

/**
 * Computes effective non-terminal reminder status (`upcoming` | `due_soon` | `notified` | `expired`).
 */
function computeDynamicReminderStatus({dueDate, schedules, currentStatus, offsetMinutes, now = new Date()}) {
    const normalized = String(currentStatus || "").toLowerCase().trim();
    if (TERMINAL_STATUSES.has(normalized)) {
        return normalized;
    }

    const dueEnd = endOfLocalDayUtc(dueDate, offsetMinutes);
    if (dueEnd && dueEnd.getTime() < now.getTime()) {
        return "expired";
    }

    const hasSent = Array.isArray(schedules) && schedules.some((s) => s.status === "sent");
    const dueWithin7Days = dueEnd && (dueEnd.getTime() - now.getTime()) <= 7 * 24 * 60 * 60 * 1000;
    const nextPendingWithin48h = Array.isArray(schedules) && schedules.some((s) => {
        if (s.status !== "pending") return false;
        const dt = parseFlexibleDate(s.scheduledAt);
        return dt && dt.getTime() >= now.getTime() && (dt.getTime() - now.getTime()) <= 48 * 60 * 60 * 1000;
    });

    if (hasSent) {
        return "notified";
    }
    if (dueWithin7Days || nextPendingWithin48h) {
        return "due_soon";
    }
    return "upcoming";
}

/**
 * Checks whether a reminder still has active pending schedules to process.
 */
function computeIsScheduledActive(status, schedules) {
    if (TERMINAL_STATUSES.has(status)) return false;
    return Array.isArray(schedules) && schedules.some((s) => s.status === "pending");
}

/**
 * Writes an audit history record under `/{tenantId}/data/reminders/{reminderId}/history`.
 */
async function appendReminderHistory({
    tenantId,
    reminderId,
    action,
    actorUid,
    actorEmail,
    actorName,
    details,
    previousStatus = null,
    newStatus = null,
    metadata = null,
}) {
    const ref = db.collection(tenantId).doc("data")
        .collection("reminders").doc(reminderId)
        .collection("history").doc();

    await ref.set({
        id: ref.id,
        action,
        actorUid: actorUid || "system",
        actorEmail: actorEmail || "",
        actorName: actorName || "System",
        details: details || "",
        previousStatus,
        newStatus,
        metadata: metadata || {},
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
    });
}

function extractValidEmail(obj) {
    if (!obj || typeof obj !== "object") return "";
    for (const key of ["Email", "email", "userEmail", "mail"]) {
        const val = String(obj[key] || "").trim();
        if (val && val.includes("@")) return val;
    }
    return "";
}

/**
 * Resolves the assigned engineer or responsible staff recipient details.
 */
async function resolveAssignedStaffRecipient(tenantId, appId = "data", assignedStaffId = "", assignedStaffName = "") {
    const staffId = String(assignedStaffId || "").trim();
    const rawStaffName = String(assignedStaffName || "").trim();
    const lowerRaw = rawStaffName.toLowerCase();
    const staffName = ["not assigned", "unassigned", "none", "n/a", "null"].includes(lowerRaw)
        ? ""
        : rawStaffName;
    if (!staffId && !staffName) return null;

    let resolvedId = staffId;
    let resolvedName = staffName;
    let resolvedEmail = "";
    let resolvedPhone = "";
    let resolvedRole = "";
    let isEngineer = false;

    const applyUserRecord = (docId, d, defaultRole = "") => {
        if (!d) return;
        const role = String(d.role || defaultRole || "").toLowerCase().trim();
        if (!resolvedId) resolvedId = docId;
        if (!resolvedName) {
            resolvedName = String(d.Username || d.name || d.email || "").trim();
        }
        if (!resolvedEmail) resolvedEmail = extractValidEmail(d);
        if (!resolvedPhone) {
            resolvedPhone = String(d.Phone || d.phone || "").trim();
        }
        if (!resolvedRole && role) resolvedRole = role;
        if (role === "engineer" || defaultRole === "engineer") {
            isEngineer = true;
        }
    };

    if (staffId) {
        try {
            const userDoc = await db.collection(tenantId).doc(appId).collection("users").doc(staffId).get();
            if (userDoc.exists) {
                applyUserRecord(userDoc.id, userDoc.data());
            }
        } catch (err) {
            console.warn(`[REMINDERS STAFF WARN] users lookup failed for ${staffId}:`, err.message);
        }

        try {
            const engDoc = await db.collection(tenantId).doc(appId).collection("EngineerLogin").doc(staffId).get();
            if (engDoc.exists) {
                applyUserRecord(engDoc.id, engDoc.data(), "engineer");
            }
        } catch (err) {
            console.warn(`[REMINDERS STAFF WARN] EngineerLogin doc lookup failed for ${staffId}:`, err.message);
        }
    }

    const nameToMatch = resolvedName || staffName;
    if (nameToMatch && (!resolvedEmail || !isEngineer)) {
        const targetLower = nameToMatch.toLowerCase();
        try {
            const engQuery = await db.collection(tenantId).doc(appId)
                .collection("EngineerLogin")
                .where("Username", "==", nameToMatch)
                .limit(1)
                .get();
            if (!engQuery.empty) {
                applyUserRecord(engQuery.docs[0].id, engQuery.docs[0].data(), "engineer");
            } else {
                const allEngSnap = await db.collection(tenantId).doc(appId)
                    .collection("EngineerLogin")
                    .limit(100)
                    .get();
                for (const doc of allEngSnap.docs) {
                    const d = doc.data() || {};
                    const candidate = String(d.Username || d.name || "").trim().toLowerCase();
                    if (candidate && candidate === targetLower) {
                        applyUserRecord(doc.id, d, "engineer");
                        break;
                    }
                }
            }
        } catch (err) {
            console.warn(`[REMINDERS STAFF WARN] EngineerLogin name lookup failed for ${nameToMatch}:`, err.message);
        }
    }

    if (nameToMatch && !resolvedEmail) {
        const targetLower = nameToMatch.toLowerCase();
        try {
            const usersSnap = await db.collection(tenantId).doc(appId)
                .collection("users")
                .limit(100)
                .get();
            for (const doc of usersSnap.docs) {
                const d = doc.data() || {};
                const candName = String(d.Username || d.name || "").trim().toLowerCase();
                const candEmail = String(d.email || "").trim().toLowerCase();
                if ((candName && candName === targetLower) || (candEmail && candEmail === targetLower)) {
                    applyUserRecord(doc.id, d);
                    break;
                }
            }
        } catch (err) {
            console.warn(`[REMINDERS STAFF WARN] users name lookup failed for ${nameToMatch}:`, err.message);
        }
    }

    if (staffId && !resolvedEmail) {
        try {
            const globalDoc = await db.collection("global_user_directory").doc(staffId).get();
            if (globalDoc.exists) {
                const globalData = globalDoc.data() || {};
                const globalTenant = String(globalData.tenantId || "").trim();
                if (!globalTenant || globalTenant === tenantId) {
                    applyUserRecord(globalDoc.id, globalData);
                }
            }
        } catch (_) {}
    }

    return {
        id: resolvedId,
        name: resolvedName,
        email: resolvedEmail,
        phone: resolvedPhone,
        role: resolvedRole,
        isEngineer,
    };
}

/**
 * Builds a deterministic, collision-resistant idempotency key (<= 36 chars)
 * for a single reminder schedule notification event and audience.
 */
function buildReminderEventId(tenantId, reminderId, scheduleEntry, audience = "admin") {
    const schedDate = parseFlexibleDate(scheduleEntry?.scheduledAt);
    const schedMs = schedDate ? schedDate.getTime() : "";
    const schedId = String(scheduleEntry?.scheduleId || schedMs || "sched").trim();
    const digest = crypto
        .createHash("sha256")
        .update(`${tenantId}|${reminderId}|${schedId}|${schedMs}|${audience}`)
        .digest("hex")
        .slice(0, 24);
    return `rem_${audience}_${digest}`;
}

/**
 * Sends a single email directly via Nodemailer and records the delivery outcome in `mail`.
 * Uses status.state = "SENDING" while transmitting and deterministic doc IDs so retries/processMailDocument will not duplicate it.
 */
async function deliverEmailWithAudit({
    to,
    appName,
    subject,
    html,
    reminderId,
    scheduleId,
    tenantId,
    createSmtpTransporter,
}) {
    const cleanTo = String(to || "").trim().toLowerCase();
    const mailDigest = crypto
        .createHash("sha256")
        .update(`${tenantId}|${reminderId}|${scheduleId}|${cleanTo}`)
        .digest("hex")
        .slice(0, 24);
    const mailRef = db.collection("mail").doc(`rem_mail_${mailDigest}`);
    const baseDoc = {
        to,
        appName,
        message: { subject, html },
        status: {
            state: "SENDING",
            attempts: 1,
        },
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        type: "product_renewal_reminder",
        reminderId,
        scheduleId,
        tenantId,
    };

    let alreadyClaimedState = null;
    await db.runTransaction(async (tx) => {
        const existing = await tx.get(mailRef);
        if (existing.exists) {
            const state = existing.data()?.status?.state;
            if (state === "SENT" || state === "SENDING") {
                alreadyClaimedState = state;
                return;
            }
        }
        tx.set(mailRef, baseDoc);
    });

    if (alreadyClaimedState) {
        console.log(`[REMINDERS EMAIL IDEMPOTENT] Skipping duplicate email (${alreadyClaimedState}) to ${to} (mailDoc=${mailRef.id})`);
        return { sent: alreadyClaimedState === "SENT", mailDocId: mailRef.id, error: null, deduped: true };
    }

    try {
        const transporter = createSmtpTransporter();
        const fromUser = process.env.SMTP_USER || "support@rookstechnologies.com";
        const fromAppName = appName || process.env.COMPANY_NAME || "ServNex";
        console.log(`[REMINDERS EMAIL] Sending to ${to} | reminder=${reminderId} schedule=${scheduleId}`);
        await transporter.sendMail({
            from: `"${fromAppName}" <${fromUser}>`,
            to,
            subject,
            html,
        });

        await mailRef.update({
            status: {
                state: "SENT",
                sentAt: admin.firestore.FieldValue.serverTimestamp(),
                attempts: 1,
            },
        });
        console.log(`[REMINDERS EMAIL SUCCESS] Delivered to ${to} (mailDoc=${mailRef.id})`);
        return { sent: true, mailDocId: mailRef.id, error: null };
    } catch (err) {
        const msg = err?.message || String(err);
        console.error(`[REMINDERS EMAIL ERROR] Failed sending to ${to} (mailDoc=${mailRef.id}):`, msg);
        await mailRef.update({
            status: {
                state: "RETRY",
                error: msg,
                failedAt: admin.firestore.FieldValue.serverTimestamp(),
                attempts: 1,
                nextRetryAt: admin.firestore.Timestamp.fromDate(new Date(Date.now() + 2 * 60000)),
            },
        }).catch(() => {});
        return { sent: false, mailDocId: mailRef.id, error: msg };
    }
}

/**
 * Dispatches In-App/FCM notification and Organization Email for a due schedule entry.
 */
async function dispatchScheduleNotifications({
    tenantId,
    appId = "data",
    reminderId,
    reminderData,
    scheduleEntry,
    deps,
}) {
    const {
        getTenantBranding,
        buildBrandedEmailHtml,
        getAdminTokenDocs,
        sendNotification,
        createSmtpTransporter,
    } = deps;
    const offsetMinutes = resolveTimezoneOffsetMinutes(
        reminderData.timezoneOffsetMinutes,
        reminderData.timezoneName
    );
    const tzLabel = ` (${String(reminderData.timezoneName || DEFAULT_TIMEZONE_NAME).trim()})`;

    const channels = reminderData.notificationChannels || {inApp: true, email: true};
    const sendInApp = channels.inApp !== false;
    const sendEmail = channels.email !== false;

    const categoryMeta = CATEGORY_CONFIG[reminderData.mainCategory] || {label: reminderData.mainCategory || "Reminder"};
    const categoryLabel = categoryMeta.label;
    const subcategory = reminderData.subcategory || "";
    const title = reminderData.reminderTitle || `${reminderData.itemName || categoryLabel} Reminder`;
    const customerName = reminderData.customerName || "Customer";
    const customerTypeLabel = (reminderData.customerType || "normal").toLowerCase() === "amc"
        ? "AMC Customer"
        : "Normal Customer";
    const itemName = reminderData.itemName || "";
    const dueDateStr = formatInTimezone(reminderData.dueDate, offsetMinutes, false);
    const scheduledStr = formatInTimezone(scheduleEntry.scheduledAt, offsetMinutes, true) + tzLabel;
    const isFollowUp = Boolean(scheduleEntry.isPostExpiryFollowUp);

    const assignedRecipient = await resolveAssignedStaffRecipient(
        tenantId,
        appId,
        reminderData.assignedStaffId,
        reminderData.assignedStaffName
    );

    let inAppSaved = false;
    let pushSentCount = 0;
    let pushAttemptedCount = 0;
    let pushDelivered = false;
    let inAppDelivered = false;
    let emailDelivered = false;
    let orgEmailDelivered = false;
    let staffEmailDelivered = false;
    let resolvedOrgEmail = "";
    let resolvedStaffEmail = "";
    const errors = [];
    const notes = [];

    if (sendInApp) {
        try {
            const alertTitle = isFollowUp ? `Follow-up Reminder: ${title}` : title;
            const bodyParts = [
                `${customerName} (${customerTypeLabel})`,
                `${categoryLabel}${subcategory ? ` • ${subcategory}` : ""}`,
                itemName ? `Item: ${itemName}` : "",
                `Due: ${dueDateStr}`,
            ].filter(Boolean);
            const alertBody = bodyParts.join(" | ");

            const notificationsCol = db.collection(tenantId)
                .doc(appId)
                .collection("notifications");
            const adminEventId = buildReminderEventId(tenantId, reminderId, scheduleEntry, "admin");
            const notifRef = notificationsCol.doc(adminEventId);
            let adminCreatedNow = false;

            await db.runTransaction(async (tx) => {
                const existing = await tx.get(notifRef);
                if (existing.exists) {
                    return;
                }
                adminCreatedNow = true;
                tx.set(notifRef, {
                    audience: "admin",
                    title: alertTitle,
                    body: alertBody,
                    type: "product_renewal_reminder",
                    eventId: adminEventId,
                    notificationId: adminEventId,
                    reminderId: String(reminderId),
                    scheduleId: String(scheduleEntry.scheduleId || ""),
                    mainCategory: reminderData.mainCategory || "",
                    subcategory,
                    customerName,
                    dueDate: dueDateStr,
                    screen: "reminder_detail",
                    tenantId: String(tenantId),
                    seen: false,
                    fcmProcessed: true,
                    fcmProcessedAt: admin.firestore.FieldValue.serverTimestamp(),
                    timestamp: admin.firestore.FieldValue.serverTimestamp(),
                    createdAt: admin.firestore.FieldValue.serverTimestamp(),
                    additionalData: {
                        eventId: adminEventId,
                        notificationId: adminEventId,
                        reminderId: String(reminderId),
                        scheduleId: String(scheduleEntry.scheduleId || ""),
                        mainCategory: String(reminderData.mainCategory || ""),
                        customerName: String(customerName),
                        dueDate: String(dueDateStr),
                        screen: "reminder_detail",
                    },
                });
            });

            inAppSaved = true;
            if (!adminCreatedNow) {
                console.log(`[REMINDERS IDEMPOTENT] Admin notification ${adminEventId} already exists; skipping duplicate in-app & FCM dispatch.`);
            } else {
                console.log(`[REMINDERS IN-APP] Saved admin notification ${notifRef.id} in ${tenantId}/${appId}`);

                // Send Push Notifications to unique registered admin device tokens
                if (typeof getAdminTokenDocs === "function" && typeof sendNotification === "function") {
                    const adminDocs = await getAdminTokenDocs(tenantId, appId);
                    if (adminDocs.length === 0) {
                        console.warn(`[REMINDERS PUSH WARN] No admin FCM token documents found in ${tenantId}/${appId}`);
                        notes.push("In-app saved; no registered admin FCM device tokens for push");
                    } else {
                        const sentAdminTokens = new Set();
                        const fcmPayload = {
                            notification: { title: alertTitle, body: alertBody },
                            data: {
                                type: "product_renewal_reminder",
                                notificationType: "product_renewal_reminder",
                                eventId: adminEventId,
                                notificationId: adminEventId,
                                reminderId: String(reminderId),
                                scheduleId: String(scheduleEntry.scheduleId || ""),
                                mainCategory: String(reminderData.mainCategory || ""),
                                customerName: String(customerName),
                                dueDate: String(dueDateStr),
                                tenantId: String(tenantId),
                                role: "admin",
                                screen: "reminder_detail",
                            },
                            _excludeTokens: sentAdminTokens,
                        };
                        for (const tDoc of adminDocs) {
                            const pr = await sendNotification(tenantId, appId, "admin", tDoc.id, fcmPayload);
                            if (!pr) continue;
                            pushAttemptedCount += Number(pr.attempted || 0);
                            pushSentCount += Number(pr.sentCount || 0);
                            if (Array.isArray(pr.errors) && pr.errors.length > 0) {
                                errors.push(...pr.errors.map((e) => `Push failed: ${e}`));
                            }
                        }
                    }
                    await notifRef.update({ pushSentCount }).catch(() => {});
                }
            }

            // If an assigned engineer is selected, also notify that engineer per existing recipient pattern
            if (assignedRecipient && assignedRecipient.isEngineer && (assignedRecipient.name || assignedRecipient.id)) {
                const engBody = [
                    `Assigned to ${assignedRecipient.name || "Engineer"}`,
                    ...bodyParts,
                ].join(" | ");
                const engEventId = buildReminderEventId(tenantId, reminderId, scheduleEntry, "engineer");
                const engNotifRef = notificationsCol.doc(engEventId);
                let engCreatedNow = false;

                await db.runTransaction(async (tx) => {
                    const existing = await tx.get(engNotifRef);
                    if (existing.exists) {
                        return;
                    }
                    engCreatedNow = true;
                    tx.set(engNotifRef, {
                        audience: "engineer",
                        engineerName: assignedRecipient.name,
                        engineerId: assignedRecipient.id,
                        assignedStaffId: String(reminderData.assignedStaffId || assignedRecipient.id || ""),
                        assignedStaffName: String(reminderData.assignedStaffName || assignedRecipient.name || ""),
                        userId: assignedRecipient.id,
                        title: alertTitle,
                        body: engBody,
                        type: "product_renewal_reminder",
                        eventId: engEventId,
                        notificationId: engEventId,
                        reminderId: String(reminderId),
                        scheduleId: String(scheduleEntry.scheduleId || ""),
                        mainCategory: reminderData.mainCategory || "",
                        subcategory,
                        itemName: String(itemName || ""),
                        customerName,
                        dueDate: dueDateStr,
                        screen: "engineer_reminder_detail",
                        tenantId: String(tenantId),
                        seen: false,
                        fcmProcessed: true,
                        fcmProcessedAt: admin.firestore.FieldValue.serverTimestamp(),
                        timestamp: admin.firestore.FieldValue.serverTimestamp(),
                        createdAt: admin.firestore.FieldValue.serverTimestamp(),
                        additionalData: {
                            eventId: engEventId,
                            notificationId: engEventId,
                            reminderId: String(reminderId),
                            scheduleId: String(scheduleEntry.scheduleId || ""),
                            engineerName: String(assignedRecipient.name || ""),
                            engineerId: String(assignedRecipient.id || ""),
                            customerName: String(customerName || ""),
                            itemName: String(itemName || ""),
                            dueDate: String(dueDateStr || ""),
                            mainCategory: String(reminderData.mainCategory || ""),
                            subcategory: String(subcategory || ""),
                            screen: "engineer_reminder_detail",
                        },
                    });
                });

                if (!engCreatedNow) {
                    console.log(`[REMINDERS IDEMPOTENT] Engineer notification ${engEventId} already exists; skipping duplicate dispatch.`);
                } else {
                    console.log(`[REMINDERS IN-APP] Saved engineer notification ${engNotifRef.id} for ${assignedRecipient.name}`);

                    if (typeof sendNotification === "function") {
                        const engTargetId = assignedRecipient.name || assignedRecipient.id;
                        const engPushRes = await sendNotification(tenantId, appId, "engineer", engTargetId, {
                            notification: { title: alertTitle, body: engBody },
                            data: {
                                type: "product_renewal_reminder",
                                notificationType: "product_renewal_reminder",
                                eventId: engEventId,
                                notificationId: engEventId,
                                reminderId: String(reminderId),
                                scheduleId: String(scheduleEntry.scheduleId || ""),
                                engineerName: String(assignedRecipient.name || ""),
                                engineerId: String(assignedRecipient.id || ""),
                                userId: String(assignedRecipient.id || ""),
                                customerName: String(customerName || ""),
                                itemName: String(itemName || ""),
                                dueDate: String(dueDateStr || ""),
                                mainCategory: String(reminderData.mainCategory || ""),
                                subcategory: String(subcategory || ""),
                                tenantId: String(tenantId),
                                role: "engineer",
                                screen: "engineer_reminder_detail",
                            },
                        });
                        if (engPushRes) {
                            pushAttemptedCount += Number(engPushRes.attempted || 0);
                            pushSentCount += Number(engPushRes.sentCount || 0);
                            if (Array.isArray(engPushRes.errors) && engPushRes.errors.length > 0) {
                                errors.push(...engPushRes.errors.map((e) => `Engineer push failed: ${e}`));
                            }
                        }
                    }
                }
            }

            pushDelivered = pushSentCount > 0;
            const hardPushFailure = pushAttemptedCount > 0 && pushSentCount === 0;
            if (hardPushFailure) {
                notes.push("In-app saved; FCM push delivery failed for registered tokens");
            }
            inAppDelivered = inAppSaved;
        } catch (err) {
            console.error(`[REMINDERS IN-APP ERROR] Failed for reminder=${reminderId}:`, err);
            errors.push(`In-app failed: ${err.message}`);
        }
    }

    if (sendEmail) {
        try {
            const branding = await getTenantBranding(tenantId, appId, reminderData.createdByUid || null);
            const orgEmail = reminderData.organizationEmail ||
                await resolveOrganizationEmail(tenantId, reminderData.createdByUid || null, null);
            resolvedOrgEmail = String(orgEmail || "").trim();
            const staffEmail = String(assignedRecipient?.email || "").trim();
            const hasValidOrgEmail = Boolean(resolvedOrgEmail && resolvedOrgEmail.includes("@"));
            const hasValidStaffEmail = Boolean(staffEmail && staffEmail.includes("@"));
            if (hasValidStaffEmail) {
                resolvedStaffEmail = staffEmail;
            }

            if (!hasValidOrgEmail) {
                console.error(`[REMINDERS EMAIL ERROR] No valid organization email configured for tenant=${tenantId}, reminder=${reminderId}`);
                errors.push("No organization email configured");
            }

            if (hasValidOrgEmail || hasValidStaffEmail) {
                const startStr = reminderData.startDate
                    ? formatInTimezone(reminderData.startDate, offsetMinutes, false)
                    : "N/A";
                const detailsRows = [
                    ["Reminder Title", title],
                    ["Category", `${categoryLabel}${subcategory ? ` — ${subcategory}` : ""}`],
                    ["Customer", `${customerName} (${customerTypeLabel})`],
                    ifNonEmptyRow("Customer Phone", reminderData.customerPhone),
                    ifNonEmptyRow("Product / Service / Asset", itemName),
                    ifNonEmptyRow("Reference ID", reminderData.referenceId),
                    ifNonEmptyRow("Linked Barcode / Asset", reminderData.linkedBarcode),
                    ["Start / Installation Date", startStr],
                    ["Expiry / Due Date", dueDateStr, "#DC2626"],
                    ["Scheduled Alert Time", scheduledStr],
                    ifNonEmptyRow("Assigned Staff", assignedRecipient?.name || reminderData.assignedStaffName),
                    ifNonEmptyRow("Notes", reminderData.notes),
                ].filter(Boolean);

                const detailsTableHtml = `
                  <table width="100%" cellpadding="12" cellspacing="0" border="0" style="background-color:#F8FAFC; border-left:4px solid ${branding.primaryColor}; border-radius:6px; font-size:14px; border:1px solid #E2E8F0; border-left-width:4px;">
                    ${detailsRows.map(([k, v, color], i) => `
                      <tr ${i < detailsRows.length - 1 ? "style=\"border-bottom:1px solid #E2E8F0;\"" : ""}>
                        <td style="padding:10px 16px; color:#64748B; font-size:13px;">${escapeHtml(k)}:</td>
                        <td align="right" style="padding:10px 16px; font-weight:700; color:${color || "#0F172A"};">${escapeHtml(v)}</td>
                      </tr>
                    `).join("")}
                  </table>
                `;

                const bodyHtml = `
                  <p style="font-size:14px; color:#334155; line-height:1.6; margin:0 0 14px 0;">
                    ${isFollowUp
                        ? `This is a scheduled <strong>post-expiry follow-up reminder</strong> for <strong>${escapeHtml(customerName)}</strong>.`
                        : `This is your scheduled <strong>${escapeHtml(categoryLabel)}</strong> reminder for <strong>${escapeHtml(customerName)}</strong>.`}
                  </p>
                `;

                const htmlContent = buildBrandedEmailHtml({
                    branding,
                    title: isFollowUp ? `Follow-up: ${title}` : title,
                    subtitle: `${categoryLabel} • Due ${dueDateStr}`,
                    bodyHtml,
                    detailsTableHtml,
                    actionBadgeText: isFollowUp ? "Post-Expiry Follow-up" : "Reminder Alert",
                    additionalFooterNote: "Open the Reminders module in ServNex to inspect or manage this reminder.",
                });

                const subject = `${isFollowUp ? "[Follow-up] " : "[Reminder] "}${title} — Due ${dueDateStr}`;
                const baseSchedKey = String(
                    scheduleEntry.scheduleId ||
                    parseFlexibleDate(scheduleEntry.scheduledAt)?.getTime() ||
                    "sched"
                ).trim();

                if (hasValidOrgEmail) {
                    const orgMailRes = await deliverEmailWithAudit({
                        to: resolvedOrgEmail,
                        appName: branding.appName,
                        subject,
                        html: htmlContent,
                        reminderId,
                        scheduleId: baseSchedKey,
                        tenantId,
                        createSmtpTransporter,
                    });

                    orgEmailDelivered = Boolean(orgMailRes.sent);
                    if (!orgMailRes.sent) {
                        errors.push(`Org email failed: ${orgMailRes.error || "SMTP send error"}`);
                    }
                }

                // Send to assigned engineer / responsible staff if valid and distinct from organization email
                if (hasValidStaffEmail) {
                    if (hasValidOrgEmail && staffEmail.toLowerCase() === resolvedOrgEmail.toLowerCase()) {
                        staffEmailDelivered = orgEmailDelivered;
                        notes.push(`Staff email matches organization email (${staffEmail})`);
                    } else {
                        const staffMailRes = await deliverEmailWithAudit({
                            to: staffEmail,
                            appName: branding.appName,
                            subject,
                            html: htmlContent,
                            reminderId,
                            scheduleId: `${baseSchedKey}_staff`,
                            tenantId,
                            createSmtpTransporter,
                        });
                        staffEmailDelivered = Boolean(staffMailRes.sent);
                        if (!staffMailRes.sent) {
                            notes.push(`Staff email (${staffEmail}) failed: ${staffMailRes.error || "SMTP send error"}`);
                        } else {
                            notes.push(`Staff email sent to ${staffEmail}`);
                        }
                    }
                } else if (assignedRecipient && (assignedRecipient.name || assignedRecipient.id)) {
                    notes.push(`No email registered for assigned staff ${assignedRecipient.name || assignedRecipient.id}`);
                }

                emailDelivered = orgEmailDelivered || staffEmailDelivered;
            }
        } catch (err) {
            console.error(`[REMINDERS EMAIL ERROR] Unexpected failure for reminder=${reminderId}:`, err);
            errors.push(`Email failed: ${err.message}`);
        }
    }

    const allDiagnostics = [...errors, ...notes];
    return {
        sendInApp,
        sendEmail,
        inAppDelivered,
        pushDelivered,
        pushSentCount,
        pushAttemptedCount,
        emailDelivered,
        orgEmailDelivered,
        staffEmailDelivered,
        orgEmail: resolvedOrgEmail,
        staffEmail: resolvedStaffEmail,
        assignedStaffName: assignedRecipient?.name || "",
        hasChannelError: (sendInApp && !inAppDelivered) || (sendEmail && !emailDelivered),
        errorMessage: allDiagnostics.length > 0 ? allDiagnostics.join("; ") : null,
    };
}

function ifNonEmptyRow(label, value, color = null) {
    const clean = String(value || "").trim();
    if (!clean) return null;
    return [label, clean, color];
}

module.exports = function createRemindersFunctions(deps) {
    /**
     * 1. Callable: checkRemindersAccess
     */
    const checkRemindersAccess = functions
        .region("us-central1")
        .https.onCall(async (data, context) => {
            const caller = await verifyAdminCaller(context, data?.tenantId);
            const eligibility = await checkTenantRemindersEligibility(caller.tenantId, caller.uid);
            const orgEmail = await resolveOrganizationEmail(
                caller.tenantId,
                caller.uid,
                eligibility.corporateEmail
            );

            return {
                eligible: eligibility.eligible,
                planName: eligibility.planName,
                status: eligibility.status,
                expiresAtMs: eligibility.expiresAt ? eligibility.expiresAt.getTime() : null,
                reason: eligibility.reason,
                organizationEmail: orgEmail || caller.email || "",
            };
        });

    /**
     * 2. Callable: saveReminder
     * Validates role, subscription, category/subcategory, dates, custom schedules,
     * sanitizes category details, persists reminder + audit history.
     */
    const saveReminder = functions
        .region("us-central1")
        .https.onCall(async (data, context) => {
            const caller = await verifyAdminCaller(context, data?.tenantId);
            const eligibility = await checkTenantRemindersEligibility(caller.tenantId, caller.uid);
            if (!eligibility.eligible) {
                throw new HttpsError(
                    "permission-denied",
                    eligibility.reason || "Upgrade to Platinum to manage Reminders."
                );
            }

            const mainCategory = String(data?.mainCategory || "").trim();
            if (!mainCategory) {
                throw new HttpsError("invalid-argument", "Main category is required.");
            }
            const catConfig = CATEGORY_CONFIG[mainCategory] || {
                label: String(data?.mainCategoryLabel || mainCategory).trim() || mainCategory,
                requiresEquipmentCovered: false,
                requiresStartDate: false,
            };

            const subcategory = String(data?.subcategory || "").trim();
            if (!subcategory) {
                throw new HttpsError("invalid-argument", "Subcategory is required.");
            }

            const customerType = String(data?.customerType || "").trim().toLowerCase();
            if (customerType !== "amc" && customerType !== "normal") {
                throw new HttpsError("invalid-argument", "Customer type must be 'amc' or 'normal'.");
            }

            const customerId = String(data?.customerId || "").trim();
            const customerName = String(data?.customerName || "").trim();
            if (!customerName) {
                throw new HttpsError("invalid-argument", "Customer selection is required.");
            }

            const itemName = String(data?.itemName || "").trim();
            if (!itemName) {
                throw new HttpsError("invalid-argument", "Product / Service / Asset name is required.");
            }

            const sanitizedDetails = sanitizeCategoryDetails(mainCategory, data?.categoryDetails);
            if (catConfig.requiresEquipmentCovered && !sanitizedDetails.equipmentCovered) {
                throw new HttpsError("invalid-argument", "Equipment / System Covered is required for AMC Renewal.");
            }

            const startDate = parseFlexibleDate(data?.startDateMs);
            if (catConfig.requiresStartDate && !startDate) {
                throw new HttpsError("invalid-argument", `Start / Installation date is required for ${catConfig.label}.`);
            }

            const dueDate = parseFlexibleDate(data?.dueDateMs);
            if (!dueDate) {
                throw new HttpsError("invalid-argument", "Expiry / Renewal / Next Maintenance Due date is required.");
            }

            if (startDate && dueDate.getTime() < startDate.getTime()) {
                throw new HttpsError("invalid-argument", "Due date cannot be earlier than start / installation date.");
            }

            const timezoneName = String(data?.timezoneName || DEFAULT_TIMEZONE_NAME).trim() || DEFAULT_TIMEZONE_NAME;
            const offsetMinutes = resolveTimezoneOffsetMinutes(data?.timezoneOffsetMinutes, timezoneName);
            const dueEndUtc = endOfLocalDayUtc(dueDate, offsetMinutes);

            const rawSchedules = Array.isArray(data?.reminderSchedules) ? data.reminderSchedules : [];
            if (rawSchedules.length === 0) {
                throw new HttpsError("invalid-argument", "At least one custom reminder schedule date and time is required.");
            }

            const now = new Date();
            const normalizedSchedules = [];
            const seenScheduleTimes = new Set();

            for (const entry of rawSchedules) {
                const scheduledAt = parseFlexibleDate(entry?.scheduledAtMs);
                if (!scheduledAt) {
                    throw new HttpsError("invalid-argument", "Every reminder schedule must have a valid date and time.");
                }
                const isPostExpiryFollowUp = Boolean(entry?.isPostExpiryFollowUp);
                if (dueEndUtc && scheduledAt.getTime() > dueEndUtc.getTime() && !isPostExpiryFollowUp) {
                    throw new HttpsError(
                        "invalid-argument",
                        "Reminder date/time is after the expiry/due date. Enable post-expiry follow-up explicitly or choose an earlier date."
                    );
                }

                const dedupeKey = Math.floor(scheduledAt.getTime() / 60000);
                if (seenScheduleTimes.has(dedupeKey)) {
                    continue;
                }
                seenScheduleTimes.add(dedupeKey);

                const prevStatus = String(entry?.status || "pending").toLowerCase();
                const status = (prevStatus === "sent" || prevStatus === "cancelled" || prevStatus === "failed")
                    ? prevStatus
                    : "pending";

                normalizedSchedules.push({
                    scheduleId: String(entry?.scheduleId || `sch_${scheduledAt.getTime()}_${normalizedSchedules.length}`),
                    scheduledAt: admin.firestore.Timestamp.fromDate(scheduledAt),
                    isPostExpiryFollowUp,
                    label: String(entry?.label || "").trim(),
                    status,
                    sentAt: parseFlexibleDate(entry?.sentAtMs)
                        ? admin.firestore.Timestamp.fromDate(parseFlexibleDate(entry.sentAtMs))
                        : null,
                    inAppDelivered: Boolean(entry?.inAppDelivered),
                    emailDelivered: Boolean(entry?.emailDelivered),
                    errorMessage: entry?.errorMessage ? String(entry.errorMessage) : null,
                });
            }

            normalizedSchedules.sort((a, b) => a.scheduledAt.toMillis() - b.scheduledAt.toMillis());

            const rawChannels = data?.notificationChannels || {};
            const inApp = rawChannels.inApp !== false;
            const email = rawChannels.email !== false;
            if (!inApp && !email) {
                throw new HttpsError("invalid-argument", "Select at least one notification channel (In-app or Organization Email).");
            }

            const reminderId = data?.reminderId ? String(data.reminderId).trim() : null;
            const clientReminderId = data?.clientReminderId ? String(data.clientReminderId).trim() : null;
            const colRef = db.collection(caller.tenantId).doc("data").collection("reminders");
            const counterRef = db.collection(caller.tenantId).doc("data").collection("counters").doc("reminderId");

            const explicitId = reminderId || clientReminderId || null;
            const explicitRef = explicitId ? colRef.doc(explicitId) : null;
            const existingSnap = explicitRef ? await explicitRef.get() : null;
            if (reminderId && !existingSnap.exists) {
                throw new HttpsError("not-found", "Reminder record not found.");
            }
            const existingData = existingSnap?.exists ? existingSnap.data() : null;

            let highestScanned = 0;
            if (!explicitRef) {
                const allExisting = await colRef.select().get();
                for (const d of allExisting.docs) {
                    const seq = parseReminderSequenceNumber(d.id);
                    if (seq > highestScanned) highestScanned = seq;
                }
            }

            const orgEmail = await resolveOrganizationEmail(
                caller.tenantId,
                caller.uid,
                eligibility.corporateEmail
            ) || caller.email || "";

            const reminderTitle = String(data?.reminderTitle || "").trim() || `${customerName} — ${itemName}`;
            const previousStatus = existingData?.status || null;
            const nextStatus = computeDynamicReminderStatus({
                dueDate,
                schedules: normalizedSchedules,
                currentStatus: existingData && TERMINAL_STATUSES.has(existingData.status) ? "upcoming" : existingData?.status,
                offsetMinutes,
                now,
            });
            const isScheduledActive = computeIsScheduledActive(nextStatus, normalizedSchedules) ||
                (nextStatus === "expired" && normalizedSchedules.some((s) => s.status === "pending" && s.isPostExpiryFollowUp));

            const attachments = Array.isArray(data?.attachments)
                ? data.attachments
                    .filter((a) => a && a.url && a.name)
                    .map((a) => ({
                        name: String(a.name).trim(),
                        url: String(a.url).trim(),
                        type: String(a.type || "file").trim(),
                    }))
                : [];

            const payload = {
                tenantId: caller.tenantId,
                reminderTitle,
                customerType,
                customerId,
                customerName,
                customerPhone: String(data?.customerPhone || "").trim(),
                customerEmail: String(data?.customerEmail || "").trim(),
                mainCategory,
                mainCategoryLabel: catConfig.label,
                subcategory,
                itemName,
                referenceId: String(data?.referenceId || "").trim(),
                linkedBarcodeDocId: String(data?.linkedBarcodeDocId || "").trim(),
                linkedBarcode: String(data?.linkedBarcode || "").trim(),
                linkedAssetSummary: String(data?.linkedAssetSummary || "").trim(),
                startDate: startDate ? admin.firestore.Timestamp.fromDate(startDate) : null,
                dueDate: admin.firestore.Timestamp.fromDate(dueDate),
                categoryDetails: sanitizedDetails,
                reminderSchedules: normalizedSchedules,
                notificationChannels: {inApp, email},
                assignedStaffId: String(data?.assignedStaffId || "").trim(),
                assignedStaffName: String(data?.assignedStaffName || "").trim(),
                notes: String(data?.notes || "").trim(),
                attachments,
                timezoneOffsetMinutes: offsetMinutes,
                timezoneName,
                organizationEmail: orgEmail,
                status: nextStatus,
                isScheduledActive,
                createdByUid: existingData?.createdByUid || caller.uid,
                createdByEmail: existingData?.createdByEmail || caller.email,
                updatedByUid: caller.uid,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            };

            if (!existingData) {
                payload.createdAt = admin.firestore.FieldValue.serverTimestamp();
            }

            let savedReminderId;
            if (explicitRef) {
                savedReminderId = explicitRef.id;
                payload.id = savedReminderId;
                await explicitRef.set(payload, {merge: true});
            } else {
                savedReminderId = await db.runTransaction(async (tx) => {
                    const counterSnap = await tx.get(counterRef);
                    const counterLast = Number(counterSnap.data()?.lastNumber || 0) || 0;
                    let nextNum = Math.max(counterLast, highestScanned) + 1;
                    let candidateId = formatSequentialReminderId(nextNum);
                    let targetRef = colRef.doc(candidateId);

                    while ((await tx.get(targetRef)).exists) {
                        nextNum += 1;
                        candidateId = formatSequentialReminderId(nextNum);
                        targetRef = colRef.doc(candidateId);
                    }

                    payload.id = candidateId;
                    tx.set(counterRef, {
                        lastNumber: nextNum,
                        lastId: candidateId,
                        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                    }, {merge: true});
                    tx.set(targetRef, payload, {merge: true});
                    return candidateId;
                });
            }

            await appendReminderHistory({
                tenantId: caller.tenantId,
                reminderId: savedReminderId,
                action: existingData ? "edited" : "created",
                actorUid: caller.uid,
                actorEmail: caller.email,
                actorName: caller.name,
                details: existingData
                    ? `Updated reminder "${reminderTitle}" (${normalizedSchedules.length} schedule(s))`
                    : `Created ${catConfig.label} reminder "${reminderTitle}" with ${normalizedSchedules.length} schedule(s)`,
                previousStatus,
                newStatus: nextStatus,
            });

            return {
                success: true,
                id: savedReminderId,
                status: nextStatus,
            };
        });

    /**
     * 3. Callable: transitionReminderStatus
     * Supports: 'completed', 'renewed', 'cancelled', or reopening to 'upcoming'.
     * Cancels pending scheduled notifications when completed, renewed, or cancelled.
     */
    const transitionReminderStatus = functions
        .region("us-central1")
        .https.onCall(async (data, context) => {
            const caller = await verifyAdminCaller(context, data?.tenantId);
            const eligibility = await checkTenantRemindersEligibility(caller.tenantId, caller.uid);
            if (!eligibility.eligible) {
                throw new HttpsError(
                    "permission-denied",
                    eligibility.reason || "Upgrade to Platinum to manage Reminders."
                );
            }

            const reminderId = String(data?.reminderId || "").trim();
            const targetStatus = String(data?.status || "").trim().toLowerCase();
            const note = String(data?.note || "").trim();

            if (!reminderId) {
                throw new HttpsError("invalid-argument", "reminderId is required.");
            }
            if (!["completed", "renewed", "cancelled", "upcoming"].includes(targetStatus)) {
                throw new HttpsError("invalid-argument", "Invalid target status.");
            }

            const docRef = db.collection(caller.tenantId).doc("data").collection("reminders").doc(reminderId);
            const historyRef = docRef.collection("history").doc();

            const txResult = await db.runTransaction(async (tx) => {
                const snap = await tx.get(docRef);
                if (!snap.exists) {
                    throw new HttpsError("not-found", "Reminder not found.");
                }

                const d = snap.data();
                const previousStatus = String(d.status || "").trim().toLowerCase();
                if (previousStatus === targetStatus) {
                    return {success: true, status: previousStatus, deduped: true};
                }
                if (TERMINAL_STATUSES.has(previousStatus) && TERMINAL_STATUSES.has(targetStatus)) {
                    throw new HttpsError(
                        "failed-precondition",
                        `Reminder is already marked as ${previousStatus.toUpperCase()}. Reopen it first before changing status.`
                    );
                }

                const offsetMinutes = resolveTimezoneOffsetMinutes(d.timezoneOffsetMinutes, d.timezoneName);
                const dueDate = parseFlexibleDate(d.dueDate);

                const updatedSchedules = (Array.isArray(d.reminderSchedules) ? d.reminderSchedules : []).map((s) => {
                    if (TERMINAL_STATUSES.has(targetStatus) && s.status === "pending") {
                        return {...s, status: "cancelled"};
                    }
                    return s;
                });

                let resolvedStatus = targetStatus;
                if (targetStatus === "upcoming") {
                    resolvedStatus = computeDynamicReminderStatus({
                        dueDate,
                        schedules: updatedSchedules,
                        currentStatus: "upcoming",
                        offsetMinutes,
                    });
                }

                const isScheduledActive = computeIsScheduledActive(resolvedStatus, updatedSchedules);

                const updates = {
                    status: resolvedStatus,
                    reminderSchedules: updatedSchedules,
                    isScheduledActive,
                    updatedByUid: caller.uid,
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                };

                if (resolvedStatus === "completed") {
                    updates.completedAt = admin.firestore.FieldValue.serverTimestamp();
                } else if (resolvedStatus === "renewed") {
                    updates.renewedAt = admin.firestore.FieldValue.serverTimestamp();
                } else if (resolvedStatus === "cancelled") {
                    updates.cancelledAt = admin.firestore.FieldValue.serverTimestamp();
                    updates.cancellationReason = note;
                } else if (targetStatus === "upcoming") {
                    updates.completedAt = admin.firestore.FieldValue.delete();
                    updates.renewedAt = admin.firestore.FieldValue.delete();
                    updates.cancelledAt = admin.firestore.FieldValue.delete();
                    updates.cancellationReason = admin.firestore.FieldValue.delete();
                }

                tx.update(docRef, updates);
                tx.set(historyRef, {
                    id: historyRef.id,
                    action: resolvedStatus,
                    actorUid: caller.uid,
                    actorEmail: caller.email || "",
                    actorName: caller.name || "System",
                    details: note || `Status changed from ${previousStatus} to ${resolvedStatus}`,
                    previousStatus,
                    newStatus: resolvedStatus,
                    metadata: {},
                    timestamp: admin.firestore.FieldValue.serverTimestamp(),
                });

                return {success: true, status: resolvedStatus};
            });

            return txResult;
        });

    /**
     * 4. Scheduled Dispatcher: processScheduledReminders
     * Runs every minute in Asia/Kolkata (IST) to send due custom reminder notifications
     * (In-app/FCM + Email), claim schedules atomically with a "processing" lock before
     * delivery, record Sent/Failed ONLY after delivery completes, update status & audit
     * history, and expire past-due reminders.
     */
    const processScheduledReminders = functions
        .region("us-central1")
        .runWith({memory: "256MB", timeoutSeconds: 120})
        .pubsub.schedule("* * * * *")
        .timeZone("Asia/Kolkata")
        .retryConfig({retryCount: 0})
        .onRun(async () => {
            const now = new Date();
            const tenantEligibilityCache = new Map();
            console.log(`[REMINDERS SCHEDULER] Tick started at ${formatInTimezone(now, DEFAULT_TIMEZONE_OFFSET_MINUTES, true)} (Asia/Kolkata)`);

            const getEligibility = async (tenantId) => {
                if (tenantEligibilityCache.has(tenantId)) {
                    return tenantEligibilityCache.get(tenantId);
                }
                const res = await checkTenantRemindersEligibility(tenantId);
                tenantEligibilityCache.set(tenantId, res);
                return res;
            };

            let reminderDocs = [];
            try {
                const activeSnap = await db.collectionGroup("reminders")
                    .where("isScheduledActive", "==", true)
                    .get();
                reminderDocs = activeSnap.docs;
            } catch (cgErr) {
                const msg = cgErr?.message || String(cgErr);
                if (cgErr?.code === 9 || msg.includes("FAILED_PRECONDITION") || msg.includes("index")) {
                    console.warn(`[REMINDERS INDEX FALLBACK] collectionGroup index not ready yet (${msg}); querying eligible tenants via active subscriptions.`);
                    const activeSubs = await db.collectionGroup("subscription")
                        .where("status", "in", ["active", "trial", "trialing"])
                        .get();
                    const seenTenants = new Set();
                    for (const subDoc of activeSubs.docs) {
                        const tId = subDoc.ref.path.split("/")[0];
                        if (!tId || seenTenants.has(tId)) continue;
                        seenTenants.add(tId);
                        const tSnap = await db.collection(tId)
                            .doc("data")
                            .collection("reminders")
                            .where("isScheduledActive", "==", true)
                            .get();
                        reminderDocs.push(...tSnap.docs);
                    }
                } else {
                    throw cgErr;
                }
            }

            if (reminderDocs.length === 0) {
                console.log("[REMINDERS SCHEDULER] No active scheduled reminders found.");
                return null;
            }

            console.log(`[REMINDERS SCHEDULER] Inspecting ${reminderDocs.length} active reminder(s).`);

            const seenReminderPaths = new Set();
            for (const doc of reminderDocs) {
                if (seenReminderPaths.has(doc.ref.path)) continue;
                seenReminderPaths.add(doc.ref.path);
                const pathParts = doc.ref.path.split("/");
                const tenantId = pathParts[0];
                const appId = pathParts[1] || "data";
                if (!tenantId) continue;

                try {
                    const eligibility = await getEligibility(tenantId);
                    if (!eligibility.eligible) {
                        console.log(`[REMINDERS SKIP] Tenant ${tenantId} is not eligible (${eligibility.reason || "inactive"}) for reminder ${doc.id}`);
                        continue;
                    }

                    const d = doc.data();
                    if (TERMINAL_STATUSES.has(String(d.status || "").toLowerCase())) {
                        await doc.ref.update({
                            isScheduledActive: false,
                            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                        });
                        continue;
                    }

                    const offsetMinutes = resolveTimezoneOffsetMinutes(d.timezoneOffsetMinutes, d.timezoneName);
                    const dueDate = parseFlexibleDate(d.dueDate);
                    const schedules = Array.isArray(d.reminderSchedules) ? d.reminderSchedules : [];

                    // Collect pending schedules due right now (or stale "processing" locks)
                    const dueIndices = [];
                    for (let i = 0; i < schedules.length; i++) {
                        const s = schedules[i];
                        const st = String(s.status || "pending").toLowerCase();
                        if (st === "sent" || st === "cancelled" || st === "failed") continue;
                        if (st === "processing") {
                            const lockStartedAt = parseFlexibleDate(s.processingStartedAt);
                            if (lockStartedAt && (now.getTime() - lockStartedAt.getTime()) < PROCESSING_LOCK_TIMEOUT_MS) {
                                continue;
                            }
                        }
                        const sAt = parseFlexibleDate(s.scheduledAt);
                        if (sAt && sAt.getTime() <= now.getTime()) {
                            dueIndices.push(i);
                        }
                    }

                    // Atomically claim each due schedule with a "processing" lock (NOT "sent")
                    const claimedEntries = [];
                    if (dueIndices.length > 0) {
                        await db.runTransaction(async (tx) => {
                            const freshSnap = await tx.get(doc.ref);
                            if (!freshSnap.exists) return;
                            const freshData = freshSnap.data();
                            if (TERMINAL_STATUSES.has(String(freshData.status || "").toLowerCase())) {
                                tx.update(doc.ref, {
                                    isScheduledActive: false,
                                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                                });
                                return;
                            }

                            const freshSchedules = Array.isArray(freshData.reminderSchedules)
                                ? [...freshData.reminderSchedules]
                                : [];
                            let changed = false;

                            for (const idx of dueIndices) {
                                const entry = freshSchedules[idx];
                                if (!entry) continue;
                                const st = String(entry.status || "pending").toLowerCase();
                                if (st === "sent" || st === "cancelled" || st === "failed") continue;
                                if (st === "processing") {
                                    const lockStartedAt = parseFlexibleDate(entry.processingStartedAt);
                                    if (lockStartedAt && (now.getTime() - lockStartedAt.getTime()) < PROCESSING_LOCK_TIMEOUT_MS) {
                                        continue;
                                    }
                                }
                                const sAt = parseFlexibleDate(entry.scheduledAt);
                                if (!sAt || sAt.getTime() > now.getTime()) continue;

                                freshSchedules[idx] = {
                                    ...entry,
                                    status: "processing",
                                    processingStartedAt: admin.firestore.Timestamp.fromDate(now),
                                };
                                claimedEntries.push({idx, entry});
                                changed = true;
                            }

                            if (changed) {
                                tx.update(doc.ref, {
                                    reminderSchedules: freshSchedules,
                                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                                });
                            }
                        });
                    }

                    // Deliver notifications for claimed schedules & finalize Sent/Failed status AFTER delivery
                    if (claimedEntries.length > 0) {
                        console.log(`[REMINDERS CLAIMED] Processing ${claimedEntries.length} due schedule(s) for reminder=${doc.id} in tenant=${tenantId}`);
                        const deliveryResults = [];
                        for (const {idx, entry} of claimedEntries) {
                            const res = await dispatchScheduleNotifications({
                                tenantId,
                                appId,
                                reminderId: doc.id,
                                reminderData: d,
                                scheduleEntry: entry,
                                deps,
                            });
                            console.log(
                                `[REMINDERS DISPATCH] reminder=${doc.id} schedule=${entry.scheduleId} inApp=${res.inAppDelivered} pushSent=${res.pushSentCount} email=${res.emailDelivered}${res.errorMessage ? ` note="${res.errorMessage}"` : ""}`
                            );
                            deliveryResults.push({idx, entry, res});
                        }

                        // Persist per-schedule delivery status & recompute reminder status AFTER actual delivery
                        await db.runTransaction(async (tx) => {
                            const freshSnap = await tx.get(doc.ref);
                            if (!freshSnap.exists) return;
                            const freshData = freshSnap.data();
                            const isTerminalNow = TERMINAL_STATUSES.has(String(freshData.status || "").toLowerCase());
                            const freshSchedules = Array.isArray(freshData.reminderSchedules)
                                ? [...freshData.reminderSchedules]
                                : [];

                            let anyDeliveredInBatch = false;
                            for (const {idx, res} of deliveryResults) {
                                if (!freshSchedules[idx]) continue;
                                const anyDelivered = (res.sendInApp && res.inAppDelivered) ||
                                    (res.sendEmail && res.emailDelivered);
                                if (anyDelivered) {
                                    anyDeliveredInBatch = true;
                                }
                                const finalScheduleStatus = (!anyDelivered || res.hasChannelError)
                                    ? "failed"
                                    : "sent";

                                freshSchedules[idx] = {
                                    ...freshSchedules[idx],
                                    status: finalScheduleStatus,
                                    sentAt: anyDelivered ? admin.firestore.Timestamp.fromDate(now) : null,
                                    processingStartedAt: null,
                                    inAppDelivered: Boolean(res.inAppDelivered),
                                    pushDelivered: Boolean(res.pushDelivered),
                                    emailDelivered: Boolean(res.emailDelivered),
                                    errorMessage: res.errorMessage,
                                };
                            }

                            const freshOffset = resolveTimezoneOffsetMinutes(
                                freshData.timezoneOffsetMinutes,
                                freshData.timezoneName
                            );
                            const nextStatus = isTerminalNow
                                ? String(freshData.status).toLowerCase()
                                : computeDynamicReminderStatus({
                                    dueDate: parseFlexibleDate(freshData.dueDate),
                                    schedules: freshSchedules,
                                    currentStatus: freshData.status,
                                    offsetMinutes: freshOffset,
                                    now,
                                });
                            const nextActive = isTerminalNow
                                ? false
                                : (computeIsScheduledActive(nextStatus, freshSchedules) ||
                                    (nextStatus === "expired" && freshSchedules.some((s) => s.status === "pending" && s.isPostExpiryFollowUp)));

                            const updatePayload = {
                                reminderSchedules: freshSchedules,
                                status: nextStatus,
                                isScheduledActive: nextActive,
                                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                            };
                            if (anyDeliveredInBatch) {
                                updatePayload.lastNotifiedAt = admin.firestore.FieldValue.serverTimestamp();
                            }
                            tx.update(doc.ref, updatePayload);
                        });

                        for (const {entry, res} of deliveryResults) {
                            const schedTimeStr = formatInTimezone(entry.scheduledAt, offsetMinutes, true);
                            const anyDelivered = (res.sendInApp && res.inAppDelivered) ||
                                (res.sendEmail && res.emailDelivered);
                            const isFailure = !anyDelivered || res.hasChannelError;

                            await appendReminderHistory({
                                tenantId,
                                reminderId: doc.id,
                                action: isFailure ? "notification_failed" : "notification_sent",
                                actorUid: "system",
                                actorName: "Scheduler",
                                details: `Scheduled alert (${schedTimeStr} IST): In-App=${res.inAppDelivered ? "Sent" : "No"}${res.pushSentCount > 0 ? ` (Push=${res.pushSentCount})` : ""}, Email=${res.emailDelivered ? "Sent" : "No"}${res.orgEmail ? ` -> ${res.orgEmail} (${res.orgEmailDelivered ? "Sent" : "Failed"})` : ""}${res.staffEmail ? `, StaffEmail -> ${res.staffEmail} (${res.staffEmailDelivered ? "Sent" : "Failed"})` : ""}${res.assignedStaffName ? ` | Staff: ${res.assignedStaffName}` : ""}${res.errorMessage ? ` (${res.errorMessage})` : ""}`,
                                metadata: {
                                    scheduleId: entry.scheduleId,
                                    inAppDelivered: Boolean(res.inAppDelivered),
                                    pushDelivered: Boolean(res.pushDelivered),
                                    pushSentCount: Number(res.pushSentCount || 0),
                                    emailDelivered: Boolean(res.emailDelivered),
                                    orgEmailDelivered: Boolean(res.orgEmailDelivered),
                                    staffEmailDelivered: Boolean(res.staffEmailDelivered),
                                    orgEmail: res.orgEmail || "",
                                    staffEmail: res.staffEmail || "",
                                    assignedStaffName: res.assignedStaffName || "",
                                    errorMessage: res.errorMessage || null,
                                },
                            });
                        }
                    } else {
                        // Evaluate due_soon / expired status transitions even if no schedule fired this tick
                        const nextStatus = computeDynamicReminderStatus({
                            dueDate,
                            schedules,
                            currentStatus: d.status,
                            offsetMinutes,
                            now,
                        });
                        if (nextStatus !== d.status) {
                            const nextActive = computeIsScheduledActive(nextStatus, schedules) ||
                                (nextStatus === "expired" && schedules.some((s) => s.status === "pending" && s.isPostExpiryFollowUp));
                            await doc.ref.update({
                                status: nextStatus,
                                isScheduledActive: nextActive,
                                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                            });
                            if (nextStatus === "expired") {
                                await appendReminderHistory({
                                    tenantId,
                                    reminderId: doc.id,
                                    action: "expired",
                                    actorUid: "system",
                                    actorName: "Scheduler",
                                    details: "Reminder reached past due / expiry date.",
                                    previousStatus: d.status,
                                    newStatus: "expired",
                                });
                            }
                        }
                    }
                } catch (err) {
                    console.error(`[REMINDERS ERROR] Failed processing ${doc.id} in ${tenantId}:`, err);
                }
            }

            return null;
        });

    return {
        checkRemindersAccess,
        saveReminder,
        transitionReminderStatus,
        processScheduledReminders,
        _internals: {
            CATEGORY_CONFIG,
            DEFAULT_TIMEZONE_OFFSET_MINUTES,
            DEFAULT_TIMEZONE_NAME,
            resolveTimezoneOffsetMinutes,
            isPlanEligibleForReminders,
            formatInTimezone,
            endOfLocalDayUtc,
            maskSensitiveKey,
            sanitizeCategoryDetails,
            computeDynamicReminderStatus,
        },
    };
};
