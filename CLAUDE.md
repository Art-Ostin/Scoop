# Scoop — Project Conventions

Scoop is a SwiftUI iOS app (iOS 18+, with iOS 26 glass/material paths) backed by Firebase.
This file is the contract for all code changes — human or AI. When code and this document
disagree, either fix the code or update the document in the same PR. Never let them drift silently.

## Build & verify

```
xcodebuild -project Scoop.xcodeproj -scheme "Scoop" -configuration Debug -destination 'generic/platform=iOS Simulator' -quiet build
```

- The scheme is `Scoop`; the *target* is `Scoop Test`. Always pass the scheme, not the target.
- Judge success by exit code 0 and zero `error:` lines (`-quiet` suppresses the banner).

## Xcode project rules

- The app target uses **explicit file references**. A new `.swift` file on disk is NOT in the
  build until it is added in Xcode. Prefer appending to an existing related file; if a new file
  is required, it must be registered in `Scoop.xcodeproj` (do this in Xcode, not by hand-editing
  pbxproj while Xcode is open).
- Invariant: **every file on disk is part of the app**. No scratch files, no `Old*`/`*Test` copies,
  no commented-out file bodies — delete instead; git history is the archive.

## Layer map

```
App/        Composition root: ScoopApp, RootView, AppContainer, AppRouter
AppState/   AppDependencies (owns concrete services), Session, DefaultsManager, protocols
Data/       Services (Firebase wrappers) → Repositories (domain operations) → Loaders, Models
Features/   One folder per user-facing feature: ViewModel + UIState + Views
Shared/     Reusable components, modifiers, design tokens, static data
```

**Boundary rule: nothing in `Features/` or `Shared/` imports Firebase.** Firestore types
(`FieldValue`, `Firestore.Encoder`, query types) stay behind the repository protocols in
`AppState/DataProtocols.swift`. Business rules that touch persistence (e.g. cancellation
penalties) live in a repo method, written as one atomic batch — never as sequential writes
from a ViewModel.

## Feature template

```
Features/<Name>/
  <Name>ViewModel.swift      // @MainActor @Observable final class <Name>ViewModel
                             // + @Observable final class <Name>UIState in the same file
  Views/
    <Name>Container.swift    // the screen root; owns navigation, sheets, task lifecycles
    ...component views
```

- **ViewModel** holds data and async operations; depends only on protocols from
  `DataProtocols.swift` plus `Session`. Constructor injection, label `session:` (never `s:`).
  The parent constructs the ViewModel and passes it in (`@State var vm:` in the container) —
  child screens receive a built VM, not a bag of raw dependencies.
- **UIState** (`<Name>UIState`, no `New`/`Old` prefixes) holds ephemeral view state: selections,
  sheet/popup flags, cached UI measurements. Created by the container itself (`@State private var ui`).
- **Container views** are organized as: a small `body`, then `private` computed vars / funcs
  grouped in `extension <Name>Container { }` blocks with a one-line comment per group.
  `Features/Events/Views/EventsContainer.swift` is the reference example.
- Feature-local models live inside the feature (e.g. `Messages/Chat/Models/`); models shared
  across features live in `Data/Models/`.

## Errors, logging, placeholders

- User-initiated writes: ViewModel methods `throw`; the container catches and routes the failure
  to `InAppNotificationCenter`. `try?` is allowed only for genuinely optional reads
  (image prefetch, cache warm-up) — never for actions the user explicitly triggered.
- No `print()`. Use `os.Logger` (one static logger per subsystem) or delete the statement.
- No placeholder actions (`{ print("hello") }`) on shipping UI — wire it or mark it with a
  compile-visible `// TODO:`.

## Design tokens

- Colors: only named tokens from `Shared/Design/Colors.swift`. Text levels: `.textPrimary`,
  `.textSecondary`, `.textTertiary` (glanceable labels/icons only — never sentences),
  `.textPlaceholder`, `.textAccent` (accent-hued *type* on light backgrounds). Surfaces & lines:
  `.appCanvas`, `.fillGray` (fills, disabled buttons), `.border` (hairlines, strokes, dividers),
  `.blackFill` (opaque near-black fill for selected cells & small controls — the selected day
  cell, the search-bar clear button; a *fill*, never type — sentences use `.textPrimary`).
  Status: `.successGreen` (confirmed/accepted states only), `.dangerRed`, `.warningYellow`.
  `.actionBlue` marks a third-party hand-off out of the app (Google Maps / Reviews).
  The brand accent lives in `Assets.xcassets/AccentColor` (drives system tinting) — use `.accent`
  for fills/controls and `.textAccent` when the accent appears as text. The one fill exception is
  the wide CTA (`WideActionButton`), which wears the deeper `.textAccent` tone.
  Raw `Color(red:green:blue:)` is allowed **only inside Colors.swift**, plus the map-category
  identity gradients in `MapCategory.swift`/`MapSearchView.swift` (data, not chrome). Need a
  new color? Add a token.
- Fonts: only `Shared/Design/Fonts.swift` — `.font(.body(16, .medium))`, `.font(.title(26))`,
  `.font(.numeral(20))` (SF figures that must match a UIKit system control, e.g. the wheel picker, or stand in for one — `DigitKeyboard`'s keys),
  and the `UIFont` variants. No `.font(.system(...))` in features.
- Corners: only `CornerRadius` tokens from `Shared/Design/GeneralParameters.swift` — the 4pt
  scale (`xs/sm/md/lg/xl`), role aliases (`image`, `smallImage`), and measured system stand-ins
  (`alert`, `menuPlatter`, …). Curvature is always continuous — it's the iOS 26 SDK default, so
  **never pass `style:`** (the one sanctioned `.circular` is a rounded rect standing in for a
  true circle, e.g. `matchedTransitionSource`). True pills are `Capsule()`, true circles
  `Circle()` — never a radius the frame clamps. A rounded view inset in a rounded parent uses
  `CornerRadius.concentric(in:inset:)`. Borders go through `Shared/Design/Strokes.swift`
  (`.stroke(CornerRadius.md)`, `.capsuleStroke()`, …) so stroke and fill can't drift apart.
- Spacing: only `Spacing` tokens from `Shared/Design/GeneralParameters.swift` — a 4pt grid up
  to 16 with a 12pt rhythm above: `xxs 4 / xs 8 / sm 12 / md 16 / lg 24 / xl 36 / xxl 48 /
  xxxl 72`, plus roles: `hairline` (2, optical nudge), `labelGap` (6, a label ↔ the value it names), `gutter` (= md, full-bleed surface ↔
  screen edge), `margin` (= lg, content column ↔ screen edge), `titleGap` (= xxxl, screen
  title → its first content), `clearance` (96, content ↔ the screen edge or floating chrome
  it must clear). Author top-down: pick the role token when one fits, else the scale step.
  `spacing: 0` and bare `.padding()` are fine as-is. A numeric spacing literal is allowed only
  for **geometry** — a value that aligns to or compensates another measurement (divider ↔
  text-column alignment, grid pitch, hit-area expansion, negative optical pulls) — and must
  carry a `//Geometry:` comment. Measured system replications (`CustomAlert`, the custom
  menus) keep their measured literals. A negative padding that negates a token is written as
  the token's negation (`-Spacing.gutter`) so the pair can't drift apart.
- Shadows: only `Elevation` levels from `Shared/Design/GeneralParameters.swift`, worn via the
  `.shadow(.card)` overload — the ramp is `card → tile → image → button → softFloating →
  floating` (plus the `glass` role alias of `card` for pre-26 glass stand-ins, and the measured
  stand-in `zoomCard` — `ZoomStyle.cardShadows` collapsed to two layers — worn only by the event
  zoom's flying cover).
  Light always falls from straight above (x is 0); each level is a
  tight contact layer plus a wide faint ambient layer. `tint:` colors only the ambient
  glow (tinted CTAs glow their own color — `.shadow(.button, tint: .accent)`).
  **A resting shadow is always full strength or absent**: `strength:` exists only to
  animate a shadow in and out (`strength: isSelected ? 1 : 0`) or for press states
  (`Elevation.pressedStrength`). A fractional literal at a call site means a level is
  missing — add one, deriving it with `Layer.halved` where it descends from another
  (`softFloating`). Raw `.shadow(color:radius:x:y:)` is allowed **only inside
  GeneralParameters.swift**, plus the measured system-replication specs that interpolate geometry
  (menu platter bloom in `DropdownCustomMenu.swift`, profile flights in
  `ProfileZoomTransition.swift`).
- Motion: only named roles from the `extension Animation` in
  `Shared/Design/GeneralParameters.swift` — the vocabulary is `.toggle` (discrete state
  flips: selection, chips, validity, checkmarks, enable/disable), `.transition` (content
  swaps & crossfades: opacity/blurReplace, text/number swaps, warning fades, tab changes),
  `.dissolve` (a `.transition` taken slowly, where the replacement *is* the event — draft
  values reverting to placeholders), `.expand` (disclosure / height reveals),
  `.present`/`.dismiss` (overlays, menus, cards
  in/out), `.move` (position settles: scroll, drag-release, layout shifts, list
  insert/remove), `.pageSlide` (a whole page sliding off for the next, or back — onboarding's steps; eased, not
  sprung, so a tapped option pill is seen before it leaves), `.quick` (sub-`.toggle` micro-feedback: near-instant dims, per-tick
  updates), `.vanish` (~20ms: a control leaving with the tap that ended its job — the note's Done; a fade, never a cut), `.handOff` (a flown copy dissolving over the identical view it just landed on), `.keyboard` (content riding the system keyboard in or out — the keyboard's own spring, measured; everything a focus moves leaves in ONE transaction on it, and it never bounces), `.followThroughRise`/`.followThroughSettle` (what a `.keyboard` ride carries landing a few points past its place and easing back — a pair driving one 0 → 1 → 0 value, the settle issued from the rise's completion), `.sprout`/`.tuck` (chrome springing out of the control that owns it and back in — the one pair that overshoots on purpose; drive a single progress with it and pose every piece from that value), `.breathe` (something held swelling and falling until it is let go — the lifted photo; the one role that repeats, ended by writing the value home under another role). Call sites read `.animation(.toggle, value:)` / `withAnimation(.move) { }`.
  Spring-first (`.smooth`/`.snappy`/`.bouncy`); a role is retuned once, here. A bare
  `withAnimation { }`, an inline `.easeInOut(0.2)`/`.spring(response:…)` at a call site, or
  `.spring(.snappy)`-style nesting is drift — use a role or add one. Press feedback stays in
  `PressEffect` (the one exception is the Edit Profile row press, `EditProfileShrinkPress.swift`: Core
  Animation springs at `ZoomStyle.pressScale` with its own single 0.3s response, see the invariants below). Measured system replications (`CustomAlert`, the in-app banner, the
  Liquid-Glass menu morphs, the chat's send flight — `SendChoreography` in
  `Features/Messages/Chat`, Apple Messages measured frame by frame) and geometry-matched hero
  flights (`ProfileZoomTransition`; `LensCover`, which mirrors `EventZoomChoreo`'s lens clocks) keep their own measured curves in-file — never flatten those
  into a role.

## UI architecture invariants (hard-won — do not "simplify" away)

- Each tab container keeps **one stable `NavigationStack` + one `AppScrollView`**; the system
  title styling (large→inline collapse, SFProRounded via `scoopNavigationBarFonts`) depends on
  both staying alive across content swaps. Pagers nest *inside* the vertical scroll.
- Profiles present at the app root **above** the TabView through
  `ZoomPresentationHost`; never hide the tab bar for them. Profiles opened from a circular avatar (the chat
  header → their profile) instead present through `.lensCover`
  (`LensCover.swift`), a fullScreenCover whose flight lands on `UserProfileImagePager`'s
  `.lensCoverTarget` pages — `ProfileImageView` draws that pager whenever there is no zoom hero. The Messages
  toolbar avatar (→ EditProfile) keeps the native `.zoom` transition by choice — don't port it to `.lensCover`. A source in a toolbar item passes `inToolbarPlatter: true`: a close hides iOS 26's glass platter around it (`PlatterView.isHidden`, instant both ways) and lands the photo wearing a rim grown to that glass. Chat hides the tab bar
  path-based on its container.
- Keep `ZoomPresentationLayer` mounted beside the `TabView` and inject its
  `ZoomPresentationHost`; otherwise profile presentations fall back inside their tab. Onboarding mounts its own pair over
  its `NavigationStack`, for the photos step's editor. The environment and the toolbar's visibility don't cross into a
  `ZoomNavigationStack`, and an `.onAppear` in one runs again as it leaves: such things stay outside it.
- A card that is an Edit Profile List row and pushes an editor presses through `.editProfileShrinkPress(route)`
  (`EditProfileShrinkPress.swift`) in place of `.editorLink(route)`: the row cell's own highlight, drawn by Core
  Animation on the cell's content. Never a SwiftUI gesture on the row (it stops pushing), a Button that writes the
  path (the List drops 52pt), or `PressAnimation` fed from a flag (it lands in one frame); any SwiftUI-driven
  release also jumps after the push's main-thread stall. Each spring keeps its own key. `wholeBox: true` shrinks a
  one-row section's white box itself (Interests, Meetup Preferences): its rounded corners are the cell
  layer's clip, so the scale rides the cell's own `transform` as animations only — a model write there is reset by
  the List's next layout pass. The press follows the row, so boxes that shrink one at a time are one row each (the
  three prompt cards), their insets sharing out the gap between them.
- In Edit Profile **cards shrink, rows light up**. A `ListItem` row (Core, Extra, Preferences) wears a rounded `.fillGray`
  highlight, 4pt inside the white box, in place of the List's own square gray (`.listRowBackground(Color.white)` silences
  that). The press is read off the cell's `isHighlighted`, never a gesture on the row. The row under an open editor is
  `\.openEditor`, from the container's path and not the cell's `isSelected`, which the List drops milliseconds after a tap.
  It clears from a `.task(id:)` on the list because the path empties while the list is off screen, where a fade is skipped.
- The **editors that open on a keyboard** (Name, College, Degree, Hometown, Media, Languages, the prompts) slide in with it on
  them and leave with it, live (`Shared/Utilities/KeyboardPush.swift`). It takes three things: the row wears
  `.keyboardPushRow(text:)`, a recognizer on the cell that keeps the lift from the List until the keyboard is up out of sight
  (`EditProfileRoute.typedText(in:)` says which rows); the field is a `KeyboardPushField`, never a focused `TextField`, as a
  keyboard asked for, or passed to another field, during a push comes as UIKit's late, dark picture; and the pushed screen wears
  `.keyboardPushPage()`, which the container gives them all. What the keyboard's window shows is lent to the page while it
  slides. Don't slide that window beside the page instead: the two are drawn on different clocks. The list and the container
  ignore the keyboard, which is up before the page is. `@FocusState` can't see these fields: several on one screen take
  `takesFocus:`. Return goes back to the list from the prompts, Name, College, Degree and Hometown, and its key is a ✓; Media and
  Languages keep the plain key, which closes the keyboard. The key is drawn before the page is there, so the field's `onReturn:`
  and the row's `kind: .doneLine` go together.
- `CustomMenu` content/footer renders in a separate UIWindow: it must be its own `View` struct,
  or `@Environment(\.customMenuDismiss)` silently no-ops.
- Photo grids reorder through `Shared/Modifiers/ReorderableGrid.swift`: `.reorderableGrid` on the grid and
  `.reorderableCell` on each cell, with the ForEach keyed by the same ids. The lift is a UIKit recognizer
  (`ReorderLiftRecognizer`: a still hold, or at once on a drag heading sideways; up or down first is the scroll's, and
  lifts too where nothing scrolls, as in onboarding) on purpose — every SwiftUI LongPress/Drag pairing starves the
  List's pan or lets the cell's Button fire after the drop. A grid inside a List row puts `.reorderLiftLayer()` on the List, because the row clips the lifted photo.

## Naming

- Screens end in `Container`; data classes in `ViewModel`; ephemeral state in `UIState`.
- No `Old`, `New`, `Test`, or typo'd names in live code (rename on sight: fix-forward with
  Xcode's Rename refactor).
- File header comments should say `Scoop` (legacy headers say `ScoopTest`; fix when touching a file).

## Standardization status

The codebase is converging on this document (see git history on branch work from July 2026).
Remaining known debt: dead-code sweep, DI label unification (`s:` → `session:`), Firebase
imports still inside `Features/` (`Events/EventsViewModel.swift`, `Onboarding/OnboardingViewModel.swift`,
`Onboarding/Login/VerifyEmailViewModel.swift`,
`Profile/EditProfile/Fields/EditNationality.swift`, and the chat models
`Messages/Chat/Models/ChatMessage.swift`, `ChatThread.swift`, `ChatState.swift` — the
`@DocumentID`/`@ServerTimestamp` wrappers the listener echo decodes through), hardcoded colors/fonts sweep, error-handling
sweep, first unit tests. When you fix an instance of debt in a file you're already touching,
do it; don't launch drive-by refactors of untouched files inside a feature PR.
