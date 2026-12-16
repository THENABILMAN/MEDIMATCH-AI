# Chikitsync: Design System

The source of truth for the web UI. Tokens live in `web/src/styles/tokens.css` and map into the Tailwind theme. Components never use raw colours or magic numbers. If this file and the code disagree, fix one of them in the same change.

**Tone:** calm, clinical but human. Striking on the home page through large type and real product, generous on patient screens, dense on admin screens.

**Source:** the visual and copy rules here follow the landing page design skill the owner adopted on 2026-11-06. `web/tests/design-rules.test.ts` enforces them. Where this file and the skill differ, the exception is listed under "Exceptions".

## 1. Reference systems

Two references inform the structure. We borrow no colour, logo, typeface or brand expression from either. Both sources are analyses of the companies' marketing sites, so we borrow proportions and habits, not product components.

| Reference | What we borrow | What we leave |
|---|---|---|
| **IBM Carbon** | One accent carrying most actions; 1px hairlines and tone steps in place of shadows; underlined tabs; a compact 14px and 12px text pair for dense views; light-handed display type that stays calm at large sizes | Square corners, blue, Plex, the dark footer |
| **Cal.com** | The 4, 8, 12, 16, 24, 32, 48 spacing rhythm; 40px controls; real interface shown as imagery instead of illustration; scheduling surfaces built as plain grids | Black buttons, pill navigation, rating stars, testimonial cards, large rounded cards |

## 2. Colour

| Token | Value | Use |
|---|---|---|
| `--ink` | `#14173F` | Primary text, and the text on gold |
| `--muted` | `#50557F` | Secondary text |
| `--surface` | `#FFFFFF` | Panels and inputs |
| `--canvas` | `#F1F2FB` | Page background |
| `--border` | `#D6D9F0` | Dividers and panel edges (decorative) |
| `--border-control` | `#6A70A6` | Boundaries of inputs and controls |
| `--primary` | `#232C9C` | Indigo: links, focus, whatever is selected, and stitched panels |
| `--primary-hover` | `#323CBD` | Hover |
| `--primary-pressed` | `#181E70` | Active state |
| `--primary-tint` | `#E7E9FC` | Selected rows and days, avatars, and quiet fields |
| `--action` | `#FFB21A` | Gold: the main action on a screen, and nothing else. Text on it is always ink |
| `--action-hover` | `#FFC14A` | Hover |
| `--action-pressed` | `#F5A100` | Active state |
| `--action-edge` | `#C47F00` | The lower edge of a gold button |
| `--rose` | `#FF6A9A` | The cross in the mark and stitched decoration. Never text |
| `--thread` | `#9AA3FF` | Stitching. Never text |
| `--ai` | `#7A2E8E` | AI-generated content only |
| `--ai-tint` | `#F7ECF9` | Background of AI content only |
| `--danger` | `#C92A2A` | Emergencies and destructive actions only |
| `--danger-pressed` | `#9C1C1C` | Active destructive button |
| `--danger-tint` | `#FDECEC` | Destructive confirmation backgrounds |
| `--warning` | `#855000` | Warning text and icons |
| `--warning-tint` | `#FFF3DC` | Warning backgrounds |
| `--success` | `#0A7549` | Success text and icons |
| `--success-tint` | `#E2F5EC` | Success backgrounds |

### Contrast matrix

Measured, not estimated. AA requires 4.5:1 for text and 3:1 for control boundaries. A unit test enforces this table.

| Foreground | Background | Ratio |
|---|---|---|
| ink | surface / canvas | 17.16 / 15.39 |
| ink | primary-tint / ai-tint | 14.26 / 14.97 |
| ink | action / action-hover / action-pressed | 9.51 / 10.60 / 8.15 |
| muted | surface / canvas | 7.13 / 6.39 |
| muted | primary-tint / ai-tint | 5.92 / 6.22 |
| white | primary / primary-hover / primary-pressed | 10.98 / 8.34 / 14.40 |
| primary | surface / canvas | 10.98 / 9.85 |
| primary-hover | primary-tint | 6.94 |
| ai | surface / ai-tint | 8.05 / 7.02 |
| white | danger / danger-pressed | 5.46 / 8.09 |
| danger | surface / danger-tint | 5.46 / 4.78 |
| warning | surface / warning-tint | 6.68 / 6.08 |
| success | surface / success-tint | 5.75 / 5.07 |
| border-control | surface / canvas | 4.69 / 4.20 |

`--border` is 1.40:1 and must never be the only boundary of a control. White on gold is 1.80:1, so it is never used.

The look is nakshi kantha, the quilting of Bengal: indigo cloth, white and gold thread. Gold marks the one thing to do next. Violet appears only on AI content and red only on emergencies and destructive actions.

No dark theme in this round.

## 3. Typography

One type family, Anek, drawn for Indian and Bangladeshi scripts together. Anek Latin is self-hosted as variable woff2 and preloaded. Anek Bangla downloads only when Bangla appears through `unicode-range`. Headings are weight 700 and slightly wide (`font-stretch: 108%`). No italics, and nothing above 700 outside the logo.

Every piece of text uses a named style, defined once with `@utility` in `web/src/index.css`. Never set a loose size or weight. Sizes are Tailwind scale steps.

| Group | Styles | Use |
|---|---|---|
| Heading | `heading-1` 60/60, `heading-2` 48/48, `heading-3` 36/40, `heading-4` 30/36, `heading-5` 24/32, `heading-6` 20/28, all bold | Page and section headings. `heading-1` is the hero |
| Title | `title-1` 20/28, `title-2` 18/28, `title-3` 16/24, `title-4` 14/20, `title-5` 12/16, semibold for 1 and 2, medium for the rest | Card titles, labels that lead a block |
| Body | `body-1` to `body-3` 16/24 semibold, medium, regular; `body-4` to `body-6` 14/20 semibold, medium, regular; `body-7` 18/28 regular; `body-8` 20/28 regular | Running text. 7 and 8 are lead text |
| Button | `button-lg` 18/28, `button-md` 16/24, `button-sm` 14/20, `button-xsm` 12/16, all bold | Text inside buttons only |
| Caption | `caption-1` 14/20 medium, `caption-2` 14/20 regular, `caption-3` to `caption-5` 12/16 semibold, medium, regular | Metadata and fine print |

- Fees, times and counts use `font-variant-numeric: tabular-nums`.
- Prose is capped at 66ch. The hero heading and subheading are capped at 680px, with line breaks where the thought breaks.
- Headings use `text-wrap: balance` and running text `text-wrap: pretty`. Headings and buttons use sentence case.
- The hero heading alone has a left to right gradient on its text, `#000000` to `#666666`.
- No hyphens inside copy, no exclamation marks.

## 4. Space, Layout and Shape

- **Spacing:** only 0, 2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 80 and 96px.
- **Grid:** 1200px maximum in the app and 1440px on the home page, with 16px side margins on mobile.
- **Breakpoints:** 360 is the minimum supported width, then `md` 768 and `lg` 1024. Chat stays one column at 720px maximum.
- **Density:** patient screens use 16px text. Admin screens use 14px text.
- **Controls:** buttons have 8px vertical padding and 12, 16 or 24px horizontal padding by size. They are at least 40px high on desktop and 44px at mobile widths.
- **Radius:** Tailwind values only. `rounded-lg` 8px for fields, `rounded-xl` 12px for buttons, navigation links and panels, `rounded-2xl` 16px for the floating bar, the home message box and the hero, which is a white card on the grey page. When a shape sits inside another with a gap under 32px, inner radius = outer radius minus the gap, applied only if the result is above 2.
- **Borders:** all the way around a card or not at all. Hairlines between rows of a list are dividers, not card borders.
- **Backgrounds:** flat, never a gradient. No dark theme yet; if one is added, use only `#000000`, `#181818`, `#1F1F1F`, `#272727`, `#313131` and `#131209`.
- **Elevation:** borders first. `--shadow-overlay` is for popovers, dialogs and sheets. `--shadow-action` is the edge under a gold button, which presses down when clicked.
- **Focus:** a 2px `--primary` ring with 2px offset, identical everywhere.

## 5. Motion and Imagery

- Every transition uses `cubic-bezier(0.22, 1, 0.36, 1)`, 200ms for colour and opacity on hover, 500ms for position. Never shorter than 200ms.
- Animate position only through `transform`. Under reduced motion, movement becomes a plain opacity change.
- **Navigation:** a compact translucent bar floats off the top edge, centred and sized to its content. The menu icon turns into a cross. On mobile the menu is a full height panel whose links arrive 60ms apart, capped at 400ms.
- **Scroll reveals:** home sections rise 32px and fade over 700ms, once, through `IntersectionObserver`.
- **Hero scroll:** the hero card sinks back up to 8% and fades by half as the first screen leaves. In how it works, the progress bar follows the scroll, later steps wait at 30% opacity and the shortlist arrives row by row. Scroll position reaches CSS through one variable, written at most once a frame, and the hero stays still under reduced motion.
- **Tagline reveal:** on the home page, one large statement starts at 30% opacity. Words reach full colour one at a time through a scroll listener throttled with `requestAnimationFrame`, and stay lit once read.
- **Loading:** skeletons shaped like the layout. A button that is busy pulses, with no spinner.
- Icons: Phosphor, in sizes 16, 20 and 24. They support labels and never replace them, except on `IconButton`, which requires an accessible name and a tooltip.

### Exceptions

- Bangla headings use a line height of 1.25, because conjuncts clip at 1.
- Buttons are 44px high at mobile widths, for touch targets.
- There are no testimonials or customer logos, because none exist. The live doctor register is the proof.

### Stitching

`web/src/components/ui/stitch.tsx` draws it as plain SVG. `StitchEdge` is a running stitch inside the edge of a panel. It marks paper: a record, a receipt or an empty state. Use them on showpiece and empty screens, never behind running text or on dense doctor and admin tables. The logo is drawn as shapes in `logo.tsx`, so it never waits for a font.

`web/src/components/ui/embroidery.tsx` sews the showpieces. `Cloth` is an indigo panel that measures its children: mark one with `motif({ kind })` and that picture is sewn there, with the quilting running around it. The kinds are `face`, `lotus`, `numeral`, `queue`, `steps`, and the pictures `record`, `capsule`, `calendar`, `chat`, `search`, `parcel` and `person`. `quiet` keeps thread away from text, and `end` is where the gold thread from the face is tied off. `StitchedText` sews one real line of text. Screen readers, search and selection still get the real text.

The drawing code is in `web/src/stitch/` and runs in a worker, so the page never waits for it. A browser that can't do this shows plain indigo and normal text. Canvases carry `data-stitches`, and `data-ready` once finished, which the screenshot tests wait for.

Embroidery carries meaning. On the live queue it is the patients ahead, on booking it is the serial number, beside the chat each petal is something Medi has understood, and on an order the gold thread reaches the last step done. A doctor's flower is half sewn while the team checks them and whole once they are verified. Never put it behind running text or on dense doctor and admin tables.

`Masthead` in `web/src/components/ui/masthead.tsx` tops a main page with its title, its first action and its own picture, and `Patch` is the small square in an empty state. `ServingStage` shows the doctor and the assistant who is being seen now. Use one large piece of cloth a page. Admin has cloth in the menu only, so its tables stay plain.

### Imagery

This policy exists because irrelevant photographs were added to the product once. Keep them out.

- **Banned:** stock photography, photos of doctors or patients, landmark or street photos, AI-generated art, decorative blobs and gradients.
- **Allowed:** (a) real product interface, (b) simple custom SVG drawings in our palette with one or two colours and a consistent stroke, used only for empty states and onboarding, (c) Phosphor icons, (d) type and space.
- Doctor avatars are initials on a tint, unless the doctor uploaded a photo.
- The home page shows the product itself in `ProductStage`, with live data from the API, and marks it as an example.
- `ProductStage` holds no inputs or buttons. A visitor must never mistake the example for the real message box.

## 6. Component Inventory

**Primitives** in `web/src/components/ui/`, on Radix with cva variants where a component has variants: Button, IconButton, Input, Textarea, Select, Combobox, Checkbox, Radio, Switch, Label and Field, Badge, Avatar, Tooltip, Dialog, Sheet, Popover, Tabs, Toast, Skeleton, Table, Pagination, EmptyState, Banner (info, warning, emergency). `ConfirmDialog` and `ErrorState` are shared compositions of these. Every state appears on `/dev/components`, a route excluded from production builds.

**Domain components:**
| Component | Note |
|---|---|
| DoctorCard | Compact and detailed variants; no stars, ever |
| VerificationBadge | States its status in words as well as colour |
| SlotPicker | Day strip and time grid, arrow-key navigation, Asia/Dhaka shown |
| AppointmentRow | Time first, tabular. The next visit is featured with a large time |
| ProductStage | The real chat on the home page, played step by step with live doctors. Inert, and labelled as an example |
| LanguageSwitch | Switches English and Bangla, and remembers the choice |
| ChatMessage | AI and patient differ by layout and a "Written by AI" label, on the violet tint |
| ChatComposer | Chips from the assistant, or fixed suggestions for older replies, and "Show me doctors now". That control is hidden before the first message, after an alert or a shortlist, and in any conversation that touched self-harm |
| EmergencyNotice | Full width, high contrast, verbatim text, `tel:` link, not dismissible, nothing beneath it |
| CrisisNotice | Self-harm only. Verbatim text, `tel:` link, not dismissible, nothing beneath it. Calm: white with no red and no siren |
| AIDisclaimer | Persistent, short, not a modal |
| FilterBar | All state in the URL; a Sheet on mobile |
| StatusTimeline | Doctor verification history, including reasons |
| CredentialViewer | Opens files through short-lived signed links |
| CredentialUploader | Checks type and size first, and reports real upload progress |
| RecommendationList | A ranked list with the reason, soonest time and fee; never a carousel |
| AuditLogTable | Sticky header, filters, dense |

## Mobile app

The Flutter app uses the same colours, fonts and stitching. `mobile/lib/theme.dart` holds the colours and text styles, `mobile/lib/stitch/` works out the threads, and `mobile/lib/widgets/cloth.dart` draws them.

- One large piece of cloth a screen, and it shows something true: the queue, the serial, what Medi knows, or how far an order has come. Forms, lists and the pharmacy's screens stay plain.
- The gold button is for the main action on the screen. In a queue, only the patient with the doctor gets a gold "Seen".
- Cloth is sewn away from the screen, then kept as a picture, so scrolling stays smooth. The text on it is real text and appears at once.
- Screens must still work with the phone's text at 1.5 times its size.

## 7. Voice and Tone

We write for someone who is worried and short of time. Plain English, short sentences, second person. Text is written for translation, so strings are whole sentences held in i18n keys, never assembled from fragments.

- **Be specific.** "Tuesday 4 Nov, 7:30 PM (Dhaka time)", not "soon".
- **Don't reassure about symptoms, and don't alarm.** Never "don't worry" or "it's probably nothing". Say what happens next.
- **Name the action.** "Book This Slot", "Cancel Appointment", not "Submit" or "Confirm".
- **Errors say what happened and what to do.** "We couldn't reach the server. Your message is saved here. Try again."
- **Empty states point forward.** "No appointments yet. Describe your symptoms to find a doctor."
- **No filler.** No "Welcome back, Karim!", "Oops!" or exclamation marks.
- **Confirmations name the consequence.** "Cancel your appointment with Dr. Hasan on Tuesday at 7:30 PM? This frees the slot for other patients."
- **AI is plainly AI.** "Written by AI. Not medical advice."
