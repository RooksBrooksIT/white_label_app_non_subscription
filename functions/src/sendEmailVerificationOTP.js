'use strict'

const crypto = require('node:crypto')
const functions = require('firebase-functions/v1')
const { initializeApp, getApps } = require('firebase-admin/app')
const { FieldValue, Timestamp, getFirestore } = require('firebase-admin/firestore')
const nodemailer = require('nodemailer')

if (!getApps().length) {
  initializeApp()
}

const db = getFirestore()

const OTP_EXPIRY_MINUTES = 10
const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

function setCorsHeaders(res) {
  res.set('Access-Control-Allow-Origin', '*')
  res.set('Access-Control-Allow-Methods', 'POST, OPTIONS')
  res.set('Access-Control-Allow-Headers', 'Content-Type, Authorization')
}

function createMailTransporter() {
  const user =
    process.env.SMTP_USER ||
    process.env.GMAIL_USER ||
    process.env.MAIL_USER ||
    'support@rookstechnologies.com'
  const pass =
    process.env.SMTP_PASS ||
    process.env.GMAIL_PASS ||
    process.env.MAIL_PASS ||
    'Rooks!123'

  const host = process.env.SMTP_HOST || 'smtp.hostinger.com'
  const port = Number(process.env.SMTP_PORT || 465)
  const secure =
    process.env.SMTP_SECURE !== undefined
      ? String(process.env.SMTP_SECURE).toLowerCase() === 'true'
      : port === 465

  return nodemailer.createTransport({
    host,
    port,
    secure,
    auth: { user, pass },
  })
}

function buildVerificationEmailHtml(otp) {
  const spacedOtp = String(otp).split('').join(' ')
  return `
    <div style="font-family: 'Segoe UI', Arial, sans-serif; background-color: #f4f6fb; padding: 32px 16px; margin: 0;">
      <div style="max-width: 520px; margin: 0 auto; background-color: #ffffff; border-radius: 12px; border: 1px solid #e5e7eb; overflow: hidden;">
        <div style="height: 4px; background-color: #16277a;"></div>
        <div style="padding: 28px 32px 20px; text-align: center; border-bottom: 1px dashed #e5e7eb;">
          <div style="display: inline-block; width: 44px; height: 44px; line-height: 44px; border-radius: 10px; background-color: #16277a; color: #ffffff; font-size: 20px; font-weight: 700;">
            S
          </div>
          <h1 style="margin: 12px 0 4px; font-size: 20px; font-weight: 700; color: #111827; letter-spacing: 0.5px;">
            SERVNEX
          </h1>
          <p style="margin: 0; font-size: 11px; color: #6b7280; letter-spacing: 1.5px;">
            SERVICE MANAGEMENT PLATFORM
          </p>
          <h2 style="margin: 22px 0 4px; font-size: 18px; font-weight: 700; color: #16277a;">
            Email Verification
          </h2>
          <p style="margin: 0; font-size: 13px; color: #6b7280;">
            One-Time Password (OTP)
          </p>
        </div>

        <div style="padding: 28px 32px;">
          <p style="margin: 0 0 22px; font-size: 14px; line-height: 1.6; color: #374151;">
            You requested to verify your email address for your <strong>ServNex</strong> account. Use the verification code below to proceed:
          </p>

          <div style="text-align: center; margin: 20px 0;">
            <div style="display: inline-block; padding: 14px 32px; border: 1.5px dashed #16277a; border-radius: 10px; background-color: #f8faff; font-size: 26px; font-weight: 700; letter-spacing: 4px; color: #16277a;">
              ${spacedOtp}
            </div>
          </div>

          <p style="margin: 16px 0 0; text-align: center; font-size: 12px; font-weight: 600; color: #dc2626;">
            This code will expire in ${OTP_EXPIRY_MINUTES} minutes.
          </p>
          <p style="margin: 20px 0 0; font-size: 12px; line-height: 1.5; color: #6b7280;">
            If you did not request an email change or verification, you can safely ignore this email.
          </p>
        </div>
      </div>
    </div>
  `
}

/**
 * Gen 1 HTTPS Cloud Function in `us-central1` so the endpoint matches:
 * https://us-central1-white-label-app-33300.cloudfunctions.net/sendEmailVerificationOTP
 *
 * Accepts `{ data: { email } }` (matching ServNex web `otpService.js`) or `{ email }`.
 * Writes `{ otp, expiresAt }` to `/otps/{cleanEmail}` (10-min expiry) for client verification.
 */
exports.sendEmailVerificationOTP = functions
  .region('us-central1')
  .https.onRequest(async (req, res) => {
    setCorsHeaders(res)

    if (req.method === 'OPTIONS') {
      return res.status(204).send('')
    }

    if (req.method !== 'POST') {
      return res.status(405).json({
        data: { success: false, message: 'Method not allowed. Use POST.' },
      })
    }

    try {
      const payload =
        req.body && typeof req.body.data === 'object' && req.body.data !== null
          ? req.body.data
          : req.body || {}

      const cleanEmail = String(payload.email || '').trim().toLowerCase()
      if (!cleanEmail || !EMAIL_REGEX.test(cleanEmail)) {
        return res.status(400).json({
          data: {
            success: false,
            message: 'A valid email address is required.',
          },
        })
      }

      const otp = String(crypto.randomInt(100000, 1000000))
      const expiresAt = Timestamp.fromMillis(
        Date.now() + OTP_EXPIRY_MINUTES * 60 * 1000
      )

      const transporter = createMailTransporter()
      const fromAddress =
        process.env.SMTP_FROM ||
        `ServNex <${process.env.SMTP_USER || process.env.GMAIL_USER || process.env.MAIL_USER || 'support@rookstechnologies.com'}>`

      await db.collection('otps').doc(cleanEmail).set({
        otp,
        expiresAt,
        purpose: 'email_verification',
        createdAt: FieldValue.serverTimestamp(),
      })

      await transporter.sendMail({
        from: fromAddress,
        to: cleanEmail,
        subject: 'ServNex - Email Verification OTP',
        text: `Your ServNex email verification OTP is ${otp}. This code will expire in ${OTP_EXPIRY_MINUTES} minutes.`,
        html: buildVerificationEmailHtml(otp),
      })

      return res.status(200).json({
        data: {
          success: true,
          message: 'Email verification OTP sent successfully.',
        },
      })
    } catch (error) {
      functions.logger.error('sendEmailVerificationOTP failed', error)
      return res.status(500).json({
        data: {
          success: false,
          message: 'Failed to send email verification OTP.',
        },
      })
    }
  })
