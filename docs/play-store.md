# QaPoBojm on Google Play: Play Console drafts

Copy-paste answers for Play Console. This file is not published on the site (`*.md` is in `.assetsignore`).
Labels below follow Google's help pages; if a label on your screen differs, trust the screen and tell Claude.

Status of prerequisites:
- [x] Privacy policy: https://qapobojm.com/privacy (live once this PR is merged)
- [x] Account deletion web page: https://qapobojm.com/delete-account
- [x] In-app account deletion: Profile → Deactivate account → type DELETE → Permanently Delete My Account
- [ ] privacy@qapobojm.com must receive mail (Cloudflare Email Routing → forward to your Gmail)
- [ ] Before launch: uploaded photos must be removed on account deletion (the policy promises "within 30 days"). The database rows are already deleted (cascade); the storage files are not.
- [ ] Recommended: rename the in-app button "Deactivate account" to "Delete account". Reviewers look for the word "delete".
- [ ] Reviewer test account (see "App access")

---

## 1. Store listing (Grow users → Store presence → Main store listing)

**App name** (max 30): `QaPoBojm: Plan with friends`

**Short description** (max 80)
- EN: `Make plans with friends: events, group chat, map of what's on near you.`
- SQ: `Bëni plane me shokët: evente, chat grupi dhe harta e asaj që po ndodh afër.`

**Full description, EN** (max 4000)

```
QaPoBojm is the easiest way to answer "So what are we doing?"

Create a plan in seconds, invite friends with a code or link, and decide together: who's in, where, and when.

EVENTS WITH FRIENDS
• Create events for football, dinner, coffee, a night out, a trip, anything
• Public, friends-only or private events with a join code
• RSVP in/out, vote on the place, see who's coming
• Event chat with replies, reactions and photos

CHAT LIKE YOU'RE USED TO
• Direct messages with photos, emoji and reactions
• Reply, unsend, mute, see when friends are active
• Message requests, block and report to keep things friendly

DISCOVER WHAT'S ON NEAR YOU
• Map of public events and local offers around you
• Filter by category and city
• Stories from events and friends

OFFERS FROM LOCAL BUSINESSES
• Happy hours and deals from verified local businesses
• Optional alerts for new events and offers in your area

YOUR DATA, YOUR CHOICE
• No ads, no trackers
• Location is only used when you allow it, and you choose who sees it
• Delete your account anytime, right in the app

Made in Prishtina.
```

**Full description, SQ**

```
QaPoBojm është mënyra më e lehtë për t'iu përgjigjur pyetjes "Qa po bojmë?"

Krijo një plan për pak sekonda, fto shokët me kod ose link dhe vendosni bashkë: kush vjen, ku dhe kur.

EVENTE ME SHOKË
• Krijo evente: futboll, darkë, kafe, dalje, udhëtim, çfarëdo
• Evente publike, vetëm për shokë, ose private me kod
• In/Out, votim për vendin, shih kush po vjen
• Chat i eventit me përgjigje, reagime dhe foto

CHAT SI NË APLIKACIONET QË I NJEH
• Mesazhe direkte me foto, emoji dhe reagime
• Përgjigju, fshij mesazhin, hesht bisedën, shih kur janë aktivë shokët
• Kërkesa për mesazhe, bllokim dhe raportim

ZBULO ÇKA PO NDODH AFËR TEJE
• Hartë me evente publike dhe oferta lokale
• Filtro sipas kategorisë dhe qytetit
• Stories nga eventet dhe shokët

OFERTA NGA BIZNESET LOKALE
• Happy hour dhe oferta nga biznese të verifikuara
• Njoftime opsionale për evente dhe oferta të reja në zonën tënde

TË DHËNAT E TUA, ZGJEDHJA JOTE
• Pa reklama, pa gjurmues
• Lokacioni përdoret vetëm kur e lejon, dhe ti zgjedh kush e sheh
• Fshije llogarinë kur të duash, direkt në aplikacion

Bërë në Prishtinë.
```

**App category:** Social (alternative: Events). **Tags:** events, social, chat, friends.
**Contact details:** email privacy@qapobojm.com, website https://qapobojm.com.

**Graphics** (files in `store-assets/`):
- App icon 512×512 PNG: `store-assets/icon-512.png`
- Feature graphic 1024×500: `store-assets/feature-graphic.png`
- Phone screenshots 1080×1920: `store-assets/screenshot-1-*.png` … (2–8 allowed)

---

## 2. App content (Policy → App content)

| Item | Answer |
|---|---|
| Privacy policy | `https://qapobojm.com/privacy` |
| Ads | **No**, the app does not contain ads |
| App access | **All or some functionality is restricted.** Give a reviewer account: create `review@qapobojm.com` with a strong password, add 1–2 demo events and a friend, then paste the credentials plus: "Sign in with email and password. Guest mode is available from the start screen." |
| Content rating | See section 4 |
| Target audience | Age groups **16–17** and **18 and over**. Not designed for children. |
| News app | No |
| COVID-19 apps | Not a COVID-19 app |
| Data safety | See section 3 |
| Government app | No |
| Financial features | None |
| Health | None |

---

## 3. Data safety

**Overview answers**
- Does your app collect or share any of the required user data types? → **Yes**
- Is all of the user data collected by your app encrypted in transit? → **Yes** (HTTPS/WSS only)
- Which account creation methods does your app support? → **Username and password** (email + password). Guest/anonymous sign-in also exists.
- Delete account URL → `https://qapobojm.com/delete-account`
- Do you provide a way for users to request that some or all of their data is deleted, without requiring them to delete their account? → **Yes** (unsend messages, delete stories/events, stop location sharing). If unsure, **No** is also acceptable.

**Shared?** For every type below: **Not shared.** Our providers (Supabase, Cloudflare, OpenStreetMap, Google Maps, Firebase) act as service providers or are user-initiated, which Google exempts from "sharing".

| Category → data type | Collected | Required or optional | Processed ephemerally | Purposes |
|---|---|---|---|---|
| Location → **Approximate location** | Yes | Optional | No | App functionality, Personalization |
| Location → **Precise location** | Yes | Optional | No | App functionality, Personalization |
| Personal info → **Name** | Yes | Required | No | App functionality, Account management |
| Personal info → **Email address** | Yes | Required (not for guests) | No | App functionality, Account management, Fraud prevention, security, and compliance |
| Personal info → **User IDs** | Yes | Required | No | App functionality, Account management |
| Messages → **Other in-app messages** | Yes | Optional | No | App functionality |
| Photos and videos → **Photos** | Yes | Optional | No | App functionality |
| App activity → **App interactions** (RSVPs, votes, joins, last active) | Yes | Required | No | App functionality |
| App activity → **Other user-generated content** (events, stories, reports) | Yes | Optional | No | App functionality, Fraud prevention, security, and compliance |
| Device or other IDs → **Device or other IDs** | Only once push notifications (FCM token) ship | Optional | No | App functionality |

Not collected: financial info, health and fitness, contacts, calendar, SMS, call logs, audio, files and docs, web browsing, installed apps, crash logs/diagnostics (unless we add a crash reporter later; if so, update this form).

**Password check note:** the HIBP breach check sends only a 5-character hash prefix and nothing identifiable. Do not declare it.

---

## 4. Content rating (IARC questionnaire)

- Email: privacy@qapobojm.com
- Category: **All other app types** (it's not a game, and not a reference/news/education app)
- Violence, sexuality, language, controlled substances, crude humor, gambling: **No** for everything (the app ships no such content of its own)
- Users can interact or communicate with each other: **Yes** (chat, comments)
- Shares the user's current physical location with other users: **Yes** (optional People map)
- Allows users to purchase digital goods: **No**
- Unrestricted internet / web browsing: **No**
- Contains user-generated content: **Yes**. Moderation: report and block for users, stories and messages.

Expected result: roughly PEGI 12 / Teen / USK 12, with "Users interact" and "Shares location" notices. Fine for a 16+ app.

---

## 5. Testing track (personal account)

1. Create the app in Play Console, then go to **Test and release → Testing → Closed testing** and create a track.
2. Upload the signed AAB (target API 36).
3. Add at least 12 testers (aim for 15–20 in case some drop out) via an email list or Google Group. They must opt in through the link and keep the app installed.
4. Wait 14 consecutive days, keep shipping updates and collecting feedback, then **Apply for production access** and answer the questions about the test.
