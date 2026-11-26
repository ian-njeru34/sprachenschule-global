# Vercel Hobby Function Budget

## Verified inventory (main branch, 2026-11-27)
This repository is a static HTML/CSS/JS project with direct Vercel Node.js API routes (not a Next.js app). The `api/` directory currently contains **9 function entrypoint files**:

1. `api/classroom-turn-credentials.js`
2. `api/meta-token-exchange.js`
3. `api/publish-blog-facebook.js`
4. `api/recording-diagnostics.js`
5. `api/registrar-create-student.js`
6. `api/registrar-create-tutor.js`
7. `api/registrar-student-access.js`
8. `api/youtube-connect.js`
9. `api/youtube-oauth-callback.js`

The official Vercel Hobby documentation currently states a limit of **12 Vercel Functions per deployment** for direct functions (each file in `api/` maps to one function). Therefore the existing project is at 9/12, not 11/12. One unified multi-provider classroom gateway would make 10/12. A recording diagnostics route can be retired when its callers are removed, since recording is out of scope, bringing it back to 9/12.

Official reference: https://vercel.com/docs/functions/runtimes

## Safe consolidation opportunities
These are good candidates because they share authentication, dependencies, and a natural domain boundary:

- **Registrar actions (3 -> 1):** combine create-student, create-tutor, and student/tutor access suspension into one authenticated `api/registrar.js` dispatcher. Keep each operation in its own internal handler module if that helps maintainability; only one route entrypoint is deployed.
- **Meta/Facebook actions (2 -> 1):** combine long-lived token exchange and blog publishing behind `api/meta.js`, with explicit action dispatch and separate permission checks for each operation.
- **YouTube OAuth (2 -> 1):** combine connect initiation (POST) and OAuth callback (GET) behind `api/youtube.js`; use an explicit callback action in the redirect URI and preserve state verification, encryption, and existing redirect behavior.
- **Recording diagnostics (1 -> 0):** remove only after a full caller search confirms no active UI sends diagnostics. The product requirement excludes recording; diagnostic telemetry may be unrelated, so inspect before removal.

If all three groups are consolidated, 9 routes become 6. Adding the multi-provider media gateway makes 7; removing the unused recording endpoint after caller verification makes 6.

## Compatibility and security requirements
- Preserve the existing public API paths with explicit Vercel rewrites or update all callers atomically. Do not break deployed pages during the migration.
- Dispatch only on an allowlist of action names; reject unknown actions and unsupported HTTP methods.
- Keep independent authorization checks inside every action. Never assume that sharing a route means sharing permission.
- Preserve OAuth callback URL registration with Google and existing Meta redirect behavior.
- Keep Supabase service-role keys, provider secrets, and OAuth secrets server-only.
- Do not combine endpoints with different trust models (for example public OAuth callbacks and authenticated actions) without strict method/action separation and CSRF/state validation.
- Test all routes on a Vercel Preview before merging to main.

## Recommended implementation order
1. Add the multi-provider gateway as one function (no one-function-per-provider files).
2. Consolidate registrar routes, then Meta routes, then YouTube routes in separate commits.
3. Verify every old endpoint path still works through rewrites and all frontend callers.
4. Remove recording-only diagnostics only after a caller audit.
5. Keep a function inventory check in the release checklist.

No Vercel production deployment or live endpoint was changed by this inventory.
