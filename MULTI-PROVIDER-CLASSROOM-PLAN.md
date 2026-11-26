# Multi-provider classroom rebuild

## Status
Design branch: `feature/multi-provider-classrooms`
Base: `main` at commit `4b326ee97a6c5195c337f53896986b1f26e8f0b2` (16 November 2026).

This branch is intentionally separate from production. Do not merge or deploy until the provider adapters, security checks, and end-to-end tests pass.

## Verified current implementation
The active `classroom.html` loads `classroom-p2p.js`, which implements a browser-to-browser WebRTC mesh using Supabase Realtime signals and Cloudflare TURN credentials. The old LiveKit serverless implementation is archived under `archive/livekit-serverless/`. Therefore, this is not simply a LiveKit reinstall: the current production path must be migrated behind a provider abstraction.

## Product requirements
- Tutor selects one provider for each scheduled class: LiveKit, 100ms, Daily, Agora, or Dyte.
- Tutor can change the provider while editing class details.
- The provider selected on the scheduled class determines all live media functions for that meeting: video, audio, screen share, participant connection, camera/microphone controls, and any supported in-meeting chat/presentation controls.
- Students do not select, configure, sign up for, or need to know the provider. They use the existing Sprachenschule dashboard and one Join Classroom action.
- The provider selection is stored per scheduled class, not per tutor or account.
- Changing a provider affects the next meeting session only. Never silently switch an in-progress meeting.
- Recording is out of scope: remove recording UI, client recording logic, storage/metadata dependencies used only for recordings, and recording setup from the classroom experience. Do not delete historical records or buckets as part of this rebuild.
- Provider credentials stay server-side. The browser receives only short-lived, class-scoped join credentials.
- Only configured and successfully tested providers should be selectable. An unconfigured provider should be shown as unavailable with a clear status, not allowed to create a class that cannot start.

## Existing school functionality to preserve
- Current Supabase project and Auth; do not create a replacement project.
- Four-month student access and suspension/approval checks.
- Multi-device sign-in behavior.
- Tutor assignment and cohort enrolment.
- Registrar permissions and class scheduling visibility rules.
- Tutor class materials, live presentation, hide/unhide controls, attendance, chat/questions, hand-raising, and mobile support.
- Existing website pages and Vercel deployment.

## Target architecture
1. **Class record**: persist a validated `video_provider` value on `scheduled_classes`.
2. **Tutor scheduling**: create/edit forms write the provider through authenticated server/database functions that verify the tutor owns the class.
3. **Join authorization**: the existing scheduled-class access check remains authoritative. A student cannot choose a provider, class, or provider room.
4. **Provider gateway**: a server endpoint reads the class provider, re-checks the caller's Supabase session, role, active access, enrolment/tutor assignment, and lesson window, then creates or returns the provider-specific short-lived token/session data.
5. **Provider adapters**: one adapter per provider implements a common contract:
   - `createOrGetSession(classRecord, role)`
   - `join(sessionCredentials, mountPoint, callbacks)`
   - `setMicrophoneEnabled(enabled)`
   - `setCameraEnabled(enabled)`
   - `startScreenShare()` / `stopScreenShare()`
   - `leave()`
   - participant and connection-state events
   - chat/reactions only where supported by that provider, with a consistent school-level fallback where necessary.
6. **Common school shell**: student and tutor keep the same Sprachenschule UI and controls. Provider-specific SDKs are hidden behind adapters. If a feature is not supported by a provider, it must be disabled clearly rather than simulated.
7. **Tutor-presence microphone lock**: enforce at the provider/server layer, not only by hiding controls. Students cannot publish audio until the assigned tutor is present; when the tutor leaves or loses their lease, student audio publication is revoked/stopped. Re-check on late join, refresh, reconnect, and multi-device tutor sessions.

## Provider configuration (server-only)
Use distinct server-side environment variables for each provider. Never place secrets in `config.js`, HTML, browser JavaScript, or committed files. The exact variable names and SDK/API versions must be pinned after checking each provider's current official documentation. Do not expose a provider as selectable until its required credentials and integration health checks pass.

## Delivery sequence
1. Inventory the current live classroom, database functions, migrations, and Vercel environment-variable names. Export a database backup before schema changes.
2. Add the provider column and secure create/edit/read functions using additive migrations. Preserve old records and all existing RLS/access checks.
3. Add tutor provider selection to Create Class and Edit Class forms.
4. Implement the server-side provider gateway and one adapter at a time, beginning with LiveKit; then 100ms, Daily, Agora, and Dyte.
5. Route student and tutor Join Classroom through the class-selected adapter. Keep the provider name out of student-facing screens and URLs.
6. Remove recording controls and recording-only code from the new classroom UI without deleting historical recordings.
7. Test all five providers with separate tutor/student accounts, including mobile, late join, reconnect, tutor departure, multiple tutor devices, screen share, chat, and concurrent classes.
8. Deploy to a Vercel Preview first. Merge to `main` only after end-to-end tests and the matching Supabase migration have been reviewed and applied.

## Release gate
Do not deploy the provider selector as a working feature until every selectable provider has a complete server token flow and client adapter. A saved provider choice must never lead to a meeting that silently falls back to a different provider.
