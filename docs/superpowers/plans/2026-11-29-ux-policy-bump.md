# UX round P — Policy bump Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One privacy-policy version for the UX round that names everything the merged tracks added (spec §12), so the gated features (age/sex in tips, avoid list, cycle) switch on for users who accept it.

**Architecture:** Text and version only, in three places together, plus core's transition set and the app's consent copy. Run by the controller after T3, T4 and T9 (or whichever of them merged) — write only the items whose features merged.

**Tech Stack:** TypeScript (admin SPA legal page), Python, Flutter.

**Spec:** `docs/superpowers/specs/2026-11-29-ux-round-design.md` §12, §13.

## Repos and commands
| Repo | Branch | Base |
|---|---|---|
| core | `feat/privacy-ux-round` | `origin/develop` after the tracks |
| app | `feat/privacy-ux-round` | `origin/develop` after the tracks |
Commands as in T1; admin frontend `cd frontend && ~/.bun/bin/bun run test`.

## Global Constraints
- Version: `2027-01-15` unless the controller sets another date; identical in core `backend/app/domain/privacy.py` (`PRIVACY_POLICY_VERSION`), core `frontend/src/pages/legal/privacyPolicy.ts` (`PRIVACY_POLICY_VERSION`), app `AppConstants.privacyPolicyVersion`; `ACCEPTED_CONSENT_VERSIONS` keeps `2026-12-15` (old builds keep working; new features need the new version).
- German text verbatim from spec §12, only for merged features; legal review before merge to `main` (lawyer).
- T9's SQL policy-version function (if T9 added one) returns the new version.

## Review Focus
1. **A user on `2026-12-15` after deploy.** Old app: everything as before; no age/sex, avoid list or cycle in prompts; cycle inserts refused. Test in Task 1.
2. **A user who accepts the new version.** Age band/sex and avoid list appear in the next tips prompt. Test in Task 1.
3. **Policy page.** Shows „Stand: 15.01.2027" and every new paragraph. Test in Task 1 (frontend).
4. **Consent screen in the app.** Shows the four `policyNews` bullets of spec §12 and „Klo-Einträge". Test in Task 2.
5. **Consent copy's withdrawal sentence** points to Ich › Meine Daten. Test in Task 2.

---

### Task 1: Core text and version
**Files:** `backend/app/domain/privacy.py`, `frontend/src/pages/legal/privacyPolicy.ts`, `frontend/src/pages/legal/PrivacyPolicyPage.test.tsx`, `backend/tests/domain/test_privacy.py`, tips-context tests (new version gates).
- [ ] TDD (tests above); commit `feat(privacy): policy 2027-01-15 for the UX round`; gates; PR.

### Task 2: App version and consent copy
**Files:** `lib/config/constants.dart`, `lib/screens/health_consent/health_consent_screen.dart` (`policyNews`), `lib/screens/health_consent/widgets/health_consent_content.dart` („Klo-Einträge", withdrawal sentence), `test/config/constants_test.dart`, `test/screens/health_consent/health_consent_screen_test.dart`.
- [ ] TDD; commit `feat(privacy): consent for the UX-round policy`; gates; PR.

## Size and device checks
Size **S**. Device check: the consent screen once after update on both platforms. **Lawyer:** the whole text before release.
