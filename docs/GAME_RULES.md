# Operator — Game Rules v2

**Status:** `rulesVersion = 2`, `schemaVersion = 2` (provisional for the event-driven boarding model and FIFO approach lane). Runtime/core boarding uses the SQ/WA/feed model and approach FIFO described in §3–§4; `Rules`, solver, validator and generator share that transition. The current `data/levels/` files are temporary development content; their stored proofs are not a CI gate, and the final campaign will be generated and proven under the locked rules/generator before release.

These rules are the single source of truth for the game, the solver, the level validator and the level generator. Any change to a rule locks a new `rulesVersion`; final campaign levels are generated and proven under the locked version (temporary development levels are replaced rather than re-solved). The runtime event-driven `BoardingModel` is the current game and core implementation: `Rules` reconstructs a quiescent model from `GameState`, solver/validator/generator use the same transition, and presentation replays the resulting events.

---

## 1. Terminology

| Term | Meaning |
| --- | --- |
| **Tourist** | A single waiting passenger with exactly one colour. |
| **Colour** | A logical destination/colour identifier. Colours are theme-independent data; active themes map them to display colours and symbols. |
| **Queue** | A vertical column of tourists at the top of the screen. Front/next tourist first. |
| **Feed stream** | The merged, deterministic sequence of tourists produced by the queues and the level's feed pattern. |
| **Waiting slot** | One place in the horizontal waiting row. Each slot holds zero or one tourist. |
| **Waiting row** | All waiting slots of the level, in visual left-to-right order. Position has no gameplay effect. |
| **Vehicle (bus)** | A car, minibus, coaster, long bus, double-decker, etc. with one colour and a seat capacity. |
| **Garage** | The Rush Hour-style area at the bottom holding all not-yet-dispatched vehicles. |
| **Facing angle** | A vehicle's orientation in the garage, an integer 0–359° (level format defines 0° = screen right/east and clockwise positive). |
| **Footprint** | The vehicle's oriented rectangle (length along facing, width across), positioned at its garage pose. Buses can only move forward along their facing angle (and back after a bump). |
| **Exit corridor** | The straight swept path of a vehicle's oriented footprint from its garage pose forward along its facing angle to the boundary of the garage viewport. Each vehicle has exactly one forward corridor. |
| **Exit-only** | Garage vehicles can only leave forward to parking; they cannot be steered, moved sideways inside the garage or returned to it. |
| **Blocker** | A remaining garage vehicle whose oriented footprint intersects another vehicle's forward swept corridor, making that corridor impassable. Arbitrarily many blockers may lie in one corridor. |
| **Unblocked** | A garage vehicle whose forward corridor contains no remaining blocker. |
| **Parking bay** | One space in the parking area. It can hold one parked vehicle of any size. |
| **Parked vehicle** | A dispatched vehicle occupying a parking bay that has not yet filled. |
| **Approach lane / approach FIFO** | Ordered queue of dispatched vehicles that have left the garage but are waiting for a parking bay. Approach vehicles occupy no bay, announce no seats and have no boarding state. |
| **Departed vehicle** | A full vehicle that has permanently left the game. |
| **Dispatch** | The player's only action: sending one unblocked vehicle out of the garage. If a parking bay is free it is assigned/parks immediately; otherwise it joins the FIFO approach lane. |
| **Cascade** | The complete automatic boarding/refill/departure resolution triggered by a dispatch or parking arrival. |
| **Remaining seats** | `capacity - onboard` for a parked vehicle. |
| **Auto-finish** | A shortcut triggered when every remaining move is guaranteed to win: all remaining garage vehicles are unblocked and fit in free parking bays (with the approach lane empty). The game sends them all itself. |

---

## 2. Level setup

A level defines:

- `W` waiting slots (`W >= 1`).
- `P` parking bays. Content targets the band 4–7; the exact value is level data.
- One or more queues and a cyclic `feedPattern` of queue indices.
- One or more vehicle definitions, each with a colour, capacity, oriented garage footprint/pose and facing angle (which determines its forward exit corridor).
- A theme/palette mapping logical colour IDs to display colours and symbols. Themes do not affect rules.

Before the first move, the game builds the feed stream and fills the board:

1. The **feed stream** is built by repeatedly drawing the next tourist according to `feedPattern` and the queues. The stream contains every tourist exactly once and has length `N`.
2. The first `W` feed tourists fill the waiting slots. Slots are filled left-to-right; this placement is visual only.
3. All vehicles start in the garage. The parking area starts empty.
4. No vehicle has boarded anyone yet.
5. The timer is armed but does not run.

### 2.1 Feed stream construction

- `feedPattern` is a non-empty cyclic list of **preferred** queue indices.
- Maintain a pattern cursor starting at the first pattern entry. For each draw:
  1. Read the preferred queue index at the pattern cursor and advance the pattern cursor by one (cyclically).
  2. If the preferred queue is non-empty, take its front tourist.
  3. Otherwise scan the queues in index order starting at the preferred index, wrapping around (`preferred, preferred+1, ..., Q-1, 0, ...`), and take the front tourist from the first non-empty queue.
  4. If every queue is empty, the feed is exhausted.
  5. Record the supplying queue and append the tourist to the feed.
- The same process supplies the initial waiting row and every later refill.
- `feedPattern = [0]` drains queue 0, then queue 1, then queue 2, and so on.
- `feedPattern = [0, 1]` alternates queues while both are non-empty; once one is empty, the remaining queue supplies the feed.
- `feedPattern = [0, 0, 1, 1]` feeds two from queue 0, two from queue 1, and so on, with the same empty-queue fallback.
- The engine must support any number of queues (`Q >= 1`) and any non-empty pattern with entries in `0..Q-1`.

### 2.2 Setup invariants

Every valid level must satisfy all of the following:

- `sum(all vehicle capacities) == N`.
- For every colour `c`: `sum(capacity of vehicles of colour c) == count(tourists of colour c in the feed)`.
- Every tourist colour has at least one vehicle of that colour, and every vehicle colour has at least one tourist.
- `W <= N`; every vehicle capacity is a positive integer.
- Every vehicle has an oriented footprint and facing angle; its single forward exit corridor is the sweep of that footprint along its facing angle to the garage boundary. `exitPaths` lists every other vehicle whose footprint intersects that corridor. Referenced IDs exist and contain no duplicates or self-references.
- **Peeling invariant:** repeatedly removing unblocked vehicles (those with a clear forward corridor) must eventually remove every vehicle. Equivalently, every non-empty subset of garage vehicles contains at least one unblocked vehicle (see section 7).
- `exitPaths` and the oriented garage geometry agree: footprints lie inside the garage rectangle and do not overlap or touch, and every forward corridor produces exactly its listed blockers.
- There is at least one winning dispatch sequence. This is proven offline and checked by the validator.
- The **initial state does not already satisfy the auto-finish condition** (section 6.2). Levels must require at least one real player decision.

---

## 3. The player action: dispatch

The player may dispatch a garage vehicle if and only if it is **unblocked** (its forward exit corridor has no remaining blockers). A free parking bay is **not** required to dispatch.

A legal dispatch does the following:

1. The vehicle leaves the garage immediately along its clear forward corridor, driving straight ahead at its facing angle out of the garage camera viewport. It is removed from the garage mask and therefore immediately stops blocking vehicles behind it. The garage is a separate location/viewport from the tourist waiting and parking area; there is no fixed exit gate or target spot in the garage. The route after leaving the camera view is not shown.
2. If a parking bay is free, the vehicle is assigned a bay and becomes parked (bays are interchangeable; presentation drives it from a fixed side/right lane onto the platform). If no bay is free, the vehicle joins the **FIFO approach lane** with no locked bay. Approach vehicles are undeparted but do not occupy a parking bay, are not in the parked set, announce no seats and do not change boarding/feed state.
3. Whenever a bay becomes free (a full parked bus requests departure), the first vehicle in the approach FIFO is promoted to that bay, occupies parking, and begins its visual arrival. Presentation drives queued buses in FIFO order through the single-occupancy lane; an approaching bus with a bay has lane priority over departures.
4. Only when a bus actually arrives at its parking platform does it announce all vacant seats to the seat queue and begin boarding (section 4). Until then it has zero onboard/seat effects.
5. Boarding proceeds through synchronous atomic event transitions; animation completions feed events back to the model.
6. The next state/outcome (section 6) is evaluated when the board settles; terminal overlays wait for active visual animations to finish. Approach-queue waiting is checked at idle once other animations/boarding settle.

A blocked vehicle is not a legal action and does not change game state or start the timer. It still produces short presentation-only feedback (section 4.4). Dispatching an unblocked vehicle when parking is full is legal and queues it in the approach lane; there is no parking-full rejection.

The first legal dispatch (including a dispatch into the approach lane) starts the level timer. The timer runs until the level reaches a terminal outcome (win, auto-finish trigger, immediate deadlock loss or early doom loss).

There is no separate core "load", "unload", recall or undo action. The optional Frank hint meta feature (section 12) does not change this: it only highlights a legal garage vehicle for the player to tap; it never dispatches or auto-plays.

---

## 4. Boarding cascade

Runtime boarding is event-driven and concurrent. A pure deterministic state model (`src/core/boarding_model.gd`) owns four structures:

- **Waiting area (WA):** the fixed array of waiting slots.
- **Seat queue (SQ):** a flat FIFO array of seats announced by arrived buses. Each SQ entry has a colour, a stable bus id (never a bay number) and a `claimed` flag. An unclaimed entry is vacant.
- **Feed (F):** the fixed feed stream plus cursor.
- **Approach FIFO:** ordered list of dispatched vehicles waiting for a bay; they have no onboard/seat/feed state until promoted and arrived.

All model transitions are synchronous and atomic; animation completion is reported back as an event (no matching decision depends on frame timing or float durations). The presentation director queues events FIFO and starts animations; it never chooses matches.

### 4.1 Transitions

1. **Bus arrival:** when a dispatched bus parks at its platform, append `capacity` vacant SQ entries (its colour and bus id) to the SQ in arrival order. Then run a matching pass: walk SQ entries left-to-right; for each unclaimed entry find the first occupied matching WA slot (left-to-right). On a match: claim the seat, remove the tourist from the WA slot (slot becomes empty), and start the tourist's animation toward that bus. Immediately request the next tourist from the feed for the emptied WA slot.
2. **Slot send → feed request:** when a WA slot is emptied by either a SQ match or a landed feed tourist that immediately matched, atomically request the next feed tourist: advance the feed cursor and reserve the next tourist/queue source; the slot stays visibly empty until the feed token animation lands. If no feed tourist remains, the slot stays empty. A slot only requests feed on an occupied→empty transition.
3. **Feed landing:** when a feed→WA animation completes, fill the WA slot with that tourist and immediately check the SQ for the first unclaimed matching seat (left-to-right). If found: claim it, empty the WA slot, start the tourist→bus animation, and request the next feed tourist for the slot in the same transition. Otherwise the tourist stays in the WA slot.
4. **Tourist reaches bus:** when a tourist→bus animation completes, remove any claimed SQ entry belonging to that bus (order among claimed seats of the same bus is irrelevant), increment the bus's onboard count and forget the tourist. If no SQ entries for that bus remain (bus full), enqueue the bus for departure. A bus that is not full stays parked.
5. **Departure queue and approach promotion:** a full bus enters the existing departure queue and obeys the approach-priority lane handoff: an approaching bus with an available bay has priority; a bus without a free bay waits before entering the lane, and a departure proceeds only when the lane is free of active/waiting approaches and other departures. A departing bus frees its platform bay; the first vehicle in the FIFO approach lane is promoted to that bay and, on actual arrival, announces its seats like any other arriving bus.

Matching order is deterministic by array order: SQ entries are served FIFO (oldest bus arrivals first), and WA slots are scanned left-to-right.

A cycle/cascade ends when there are no occupied WA slots that can match an unclaimed SQ seat, no feed tokens in flight and no passengers in flight; the board is then steady idle for structural outcomes. Auto-resolution is evaluated immediately on dispatch/departure as well as at steady idle. Newly arriving vehicles still have no batch shortcut: their seats enter the queue like any other seats.

### 4.2 Consequences and example

- A single dispatch can trigger a chain reaction of boardings, refills and departures; feed landings and bus arrivals can run concurrently in presentation.
- A tourist may wait in any slot; slot position does not affect the eventual result.
- Empty waiting slots can exist while a feed tourist is in flight, and remain empty after the feed is exhausted.
- A refilled tourist can immediately claim an older unclaimed seat and empty its slot again, requesting another feed tourist.
- Waiting a long time does not make a parked bus leave. Only filling every seat makes it leave.
- Parking a second bus of a colour while an earlier one still waits is legal; SQ FIFO serves the older bus's seats first.
- Win requires all vehicles departed; because total seats per colour equal tourists per colour and every generated seat eventually matches a tourist, all parked buses eventually fill once all feed/WA tourists are routed; parking capacity, approach FIFO order and dispatch order still determine whether the player can reach that point.
- Approach vehicles are counted separately from `parked`: `is_won()` requires garage, parked and approach all empty; `parked-size` capacity checks ignore approach vehicles until promotion. A stuck state with approach buses waiting behind full parking can deadlock/doom when no bay can free.

Example: bus A (red, 4 seats) arrives with waiting slots `[red, blue]`. A announces four red seats; SQ left-to-right pairs the first red seat with the red slot, clears that slot and immediately requests the next feed tourist (say blue) while the tourist flies to A. When the blue refill lands, it checks SQ for a blue seat; if bus B (blue) has arrived in the meantime, it claims B's first blue seat and starts flying to B, and the slot immediately requests another feed tourist. When tourists reach their buses, claimed seats are removed; a bus with no remaining SQ seats queues for departure.

### 4.3 Resolution and non-blocking animation

- All model transitions are synchronous/atomic and never await; animation completions are delivered as events in a FIFO queue. The same model transitions over the accumulated event stream always yield the same final state regardless of animation speed/frame rate.
- Presentation runs multiple tourist token flights (WA→bus and feed→WA) concurrently using fresh Tween-driven token nodes. Vertical feed queues are not animated: when a feed request removes a queue's front tourist, the displayed queue immediately shifts down one step (the next tourist takes the front position as the leaving token starts its flight). The display cursor is aligned to the feed request before capturing the source front, so the front token is always the one flying to the WA slot and source tokens never start off-screen from pending-depth offsets.
- Only motion of the same bus is chained (garage exit → lane arrival/park → later departure), and the shared terminal drive lane is single-occupancy (approaching buses priority; departures wait until lane clear). Different buses/slots run concurrently.
- **Arrival trigger:** boarding starts only when a dispatched bus finishes parking; a bus with no vacant bay waits in the FIFO approach lane before entering the lane. Dynamic bay handoff after departures is unchanged; a queued approach bus never changes owned boarding/feed state until promoted and arrived.
- **Modal/timer behavior:** opening Settings, About, leave-confirm or Vault-confirm no longer freezes animations or the timer. An active cascade continues animating and the timer keeps running while the modal is open; once the board is steady idle under a modal the timer pauses, and resumes when the modal closes.
- Taps during animations/feedback apply immediately against the latest model snapshot; duplicate/already-dispatched or blocked taps are rejected with presentation-only feedback. Full parking does not reject an unblocked dispatch; it enters the approach FIFO.
- Terminal outcomes: win is recognized when the last bus queues departure (timer stops then) and requires the approach FIFO empty; deadlock/early-doom are evaluated at steady idle after animations settle (approach-waiting jobs do not count as active visual jobs). Early-doom only applies when all terminal parking bays are occupied; stored-solution levels latch it as soon as parking fills (using the exact action tracker), which locks further dispatches so remaining garage buses stay put, while legacy levels evaluate at steady idle. Overlays appear only after active visual jobs finish. Auto-resolution starts as soon as `can_auto_finish` holds (checked on dispatch and bay-freeing departure, with steady-idle fallback; deferred by modals/demo/feedback; requires empty approach and enough free bays).
- Tourist token flight timings: base boarding 0.72s, refill flight 0.32s; currently temporarily slowed 2× (`TOURIST_ANIMATION_SLOWDOWN = 2.0`: 1.44s/0.64s) for inspection, with 25% animation speedup on tourist flights and all bus motion animations (`TOURIST_ANIMATION_SPEEDUP` / `BUS_ANIMATION_SPEEDUP = 1.25`). Vertical feed queues have no animation (immediate one-step shift on request). Auto-resolution and manual-completion speedup use 2×. The WA-slot empty pacing pause is 80 ms at normal speed.

### 4.4 Blocked-tap feedback

When the player taps a blocked vehicle, the presentation layer gives immediate visual feedback without changing the board or starting the timer:

- **Blocked vehicle:** the tapped vehicle moves forward along its facing angle until it reaches contact with the nearest blocking vehicle in its forward corridor (the blocker stays still during the approach), then at contact the blocker shakes/vibrates while the tapped vehicle backs off to its garage spot. The contact/nearest blocker is read from the core; the bump animation is presentation-only. **M5 presentation decision:** every vehicle's forward direction is communicated by its top-down vehicle art — a large dark front windshield/cab glass, front mirrors/headlights/destination board at the front, and a darker rear engine deck with louvres/exhaust/tail lights at the back — rather than a chevron. There are **no persistent blocked/unblocked markers or outlines**; players discover blocking by experimentation/bumper-car taps. Core still computes unblocked legality exactly. (Call Frank's temporary pulsing hint highlight is a separate on-demand hint, not a state marker.)
- Full parking is not a rejection: tapping an unblocked bus while all bays are occupied dispatches it into the FIFO approach lane (no parking-full warning cue).
- Feedback is non-blocking presentation-only: it never triggers a cascade, changes state, or affects the timer, and other legal bus taps can still be accepted while it plays. Repeated blocked taps while feedback is already active do not change state.

---

## 5. Waiting row, queues and icon-driven presentation

- Each waiting slot contains zero or one tourist.
- A tourist may wait in any slot; slot position does not affect matching or boarding.
- When a slot is emptied by boarding or a landed tourist matching an SQ seat, it immediately requests the next feed tourist; the slot stays visually empty while that token is in flight and stays empty if the feed is exhausted.
- Vertical queues display the not-yet-drawn feed tourists grouped by their source queue. The front tourist of each queue is nearest the waiting row. A feed request immediately removes that queue's front tourist from the display and shifts the queue down one step with no animation (the next tourist bumps into the leaving position while the token flies to the WA slot); the front display always matches the requested tourist's colour. Queue columns span the full queue panel height (cut only at the panel top below the top menu) on the window-view wall background, with no per-column guide boxes; the billboard/vault header is drawn over the upper portion. Queue tokens use a fixed 22 logical-unit diameter so their colour shapes remain legible, with deterministic per-token horizontal jitter of +/-10 logical px (stable per original queue token) so instant vertical queue shifts are easier to perceive.
- There is no separate "hidden queue" mechanic. The feed stream is fixed; the top of the queues simply limits what the player can see ahead.
- The waiting row is a compact horizontal row (~7.2% of screen height) over the window-view background; terminal platform padding is compact (~9.2% board height, ~98% vehicle fill, ~4px inner gaps) and reclaimed height extends the feed queues, shifting the waiting row downward while the garage stays in place; slots themselves are borderless (no background or border boxes) so tourists sit directly on the artwork. Above 14 waiting slots (content bound W 2–30), positions are split across two rows inside the same vertical waiting-row height (odd second row centered) rather than growing vertically.
- The HUD never shows exact tourist counts, seat counts, queue lengths or bus counts. Levels never contain decoy vehicles. Level cards in the explorer may show tourist/bus totals as selection metadata outside play.
- **Icon-driven intent:** the in-play interface uses icons, numbers and visual feedback with short text where it clarifies actions/warnings and consistent brand typography (JetBrains Mono Regular for headings/navigation/labels and body/quips/score text, OFL license in About → Licenses; UI icons use Font Awesome Free 7.3.1 Solid via `IconArt`, CC BY 4.0 icons / SIL OFL 1.1 font, with a shared button glyph ratio for consistent sizing across views). Active theme defaults to System (follows phone dark/light setting); Settings offers System, Light (Pearled Ivory), Dark (Bright Cobalt), C=64 (exact Pepto Commodore 64 palette: basic blue background `#352879`, light-blue border `#6C5EB5`, exact palette accents) and ZX Spectrum (exact palette: black ink on bright white `#FFFFFF`, palette accents). Retro themes use only exact palette hex values without shading, lightening or alpha blending. Settings also includes an accessibility Font size slider with five TeX-like levels (Tiny 0.694, Small 0.83, Normal 1.0, Large 1.2, Huge 1.44) applied through a universal scale and saved as `fontScale`, plus persisted “Auto Play on Idle” (`autoPlay`, default on) and “Weather effects” (`weatherEffects`, default on) toggles; the latter controls only the visual window-pane weather overlay (`clear`/`hot`/`plasma` randomized per opened level) and never affects gameplay. Settings labels support embedded `\n` line breaks (e.g. the two-line English “Weather\nEffects”). Reading rules is taught by tutorial levels and an idle-triggered auto-playing demo mode (section 6.6), plus the Vault/Frank meta features (section 12). The level explorer groups levels into five colour-coded ARPG difficulty tabs (Common, Uncommon, Rare, Epic, Legendary), shows a vertically scrollable card grid (drag/wheel/scrollbar) that automatically selects the tier and scrolls the next playable level into view when opened or when a tier is selected, displays solved check + score, lock/vault emblems and tourist/bus counts, and keeps vaulted levels visible but non-selectable. Selecting a level shows an animated spinner over that card until the board is ready (no separate loading screen); all modals (Settings, About, License popover, leave/Vault confirms) close on a tap outside the panel.
- **Text policy:** short text is used alongside icons/numbers where it clarifies controls or warnings (Vault/license/confirm/settings labels, About credits). UI text is localized in English, German, Spanish and Brazilian Portuguese (`pt`); the centered top-bar flag on Home/explorer/Vault (real raster flag artwork) shows the active language (USA = English, Germany = German, Bolivia = Spanish, Brazil = Brazilian Portuguese) and opens a modal to choose among the four options, persisted as the `language` setting; the level board has no flag and keeps Restart centered between Levels and About. UI strings live in `data/i18n/ui_strings.json` under stable semantic keys with explicit `en`/`de`/`es`/`pt` entries, referenced in code through constants in `src/app/ui_text.gd`; English remains the default/fallback. The localized “Better Call Frank” billboard headline and Frank's angry-bunny quips (section 12.2) live in `data/i18n/frank_quips.json` with `en`/`de`/`es`/`pt` fields. About separates “Godot License” (Godot Engine MIT + icon attribution; official localized Godot docs keep the MIT legal text verbatim in English) from “Other Licenses” (music, JetBrains Mono font and Font Awesome Free 7.3.1 icons/font, translated into German/Spanish/Portuguese) in `data/i18n/licenses.json`; URLs in license pages are underlined/accent-coloured, tappable and open through Android's default handler via `OS.shell_open`. Store/platform text is outside the game rules.
- **CRT now-playing ticker:** on the level board a single-line scrolling ticker shows the current song title once per song. It continues from its previous horizontal position when a new level opens while the ticker is still running; if it has already finished scrolling it does not restart on subsequent levels for that same song. If playback starts on a view without a ticker, entering a level starts it once.
- **Feedback explains blocks:** tapping a blocked vehicle uses section 4.4 so the player can see which vehicle is in the way without text.

---

## 6. Outcomes and obvious-win shortcut

After the cascade ends, the following checks are applied in order:

1. Win (section 6.1).
2. Auto-finish trigger (section 6.2).
3. Immediate deadlock loss (section 6.3).
4. Early doom loss (section 6.4).

### 6.1 Win

**Win:** all vehicles have departed.

Because per-colour vehicle capacity equals per-colour tourist count, this is equivalent to the whole board being empty: waiting row empty, queue feed exhausted, parking empty, garage empty, approach FIFO empty.

### 6.2 Auto-finish (obvious-win shortcut)

At rest after a cascade, if the level is not yet won and:

1. at least one vehicle remains in the garage,
2. **every** remaining garage vehicle is unblocked,
3. the approach FIFO is empty, and
4. the number of free parking bays is at least the number of vehicles remaining in the garage,

then the position is an **auto-finish** state.

Why it is guaranteed to win: all remaining vehicles can be dispatched immediately; after that every not-yet-departed vehicle is parked, so no further parking space can ever be needed. For each colour, the remaining free seats across parked vehicles equal the remaining tourists of that colour, so boarding can never stop before every tourist is served. The order of the remaining dispatches cannot change the outcome.

Behaviour:

- **Immediate auto-resolution:** when a manual dispatch or a bay-freeing departure makes `can_auto_finish` true, auto-resolution starts immediately even while previous arrivals/boarding/departures are still animating (subject to blocked-feedback, modal and demo guards; a modal close or feedback end re-checks). Steady-idle evaluation remains as a fallback.
- When auto-resolution starts, the timer stops immediately; time spent watching the auto-finish animation does not count.
- The game automatically sends every remaining garage vehicle to parking at the same time (overlapped animation), lets the boarding cascade play out, and declares a **Win**. No further player input is required once auto-resolution starts (AUTO_FINISHING locks gameplay input). Auto-resolution uses a dedicated 2× animation speed multiplier for all its tweens/waits (including active tweens at trigger) so the process remains followable but brisk; this does not change the score (timer already stopped at trigger).
- **Manual completion speedup:** if the player manually sends every garage vehicle (possible, for example, while blocked-feedback suppresses auto-resolution), then as soon as the last vehicle parks and nothing remains in the garage or on approach, the remaining cascade animations run at 2× speed without entering AUTO_FINISHING or changing the timer rule; the run resolves normally (win/loss) when the cascade finishes.
- Auto-finish is a presentation/automation shortcut over legal dispatches, not a new player action or a different win condition.
- An initial level state must not satisfy the auto-finish condition (section 2.2); levels must require at least one player decision.
- The solver still treats the game with normal single dispatches; auto-finish only skips moves whose outcome is already forced. A solver witness may still list the full dispatch order for validation.

### 6.3 Immediate deadlock loss

**Immediate deadlock loss:** the level is not won and no legal dispatch exists.

A legal dispatch exists if and only if the garage has an unblocked vehicle (parking fullness alone never blocks dispatch because unblocked buses can queue in the approach FIFO). Therefore immediate deadlock occurs at rest when no unblocked vehicle remains in the garage and no parked/approach bus can advance — including a full-parking state with unfinished/unmatched parked vehicles and no unblocked garage vehicle, or an empty garage with unfinished parked/approach vehicles.

At the end of a cascade, no parked vehicle is eligible to board. If parking is full at that point and no departure can free a bay, any approach vehicles remain stuck and no waiting tourist can board any parked vehicle; once the garage has no legal dispatch the position is deadlock.

### 6.4 Early doom loss

**Early doom loss:** the level is not won, auto-finish has not triggered, legal dispatches still exist, but the exact solver determines that the current state has no winning continuation.

- Runtime early-doom identification requires all terminal parking bays to be occupied. Stored-solution levels latch the exact result as soon as parking fills (even while a cascade is animating), preventing remaining garage buses from draining into the approach lane; the board settles and the fail overlay appears once active visual jobs finish. Legacy levels without stored solutions evaluate at steady idle. Outcome classification still checks win, auto-finish and immediate deadlock first.
- It is declared only when the exact solver returns "not winnable" for the current state. Heuristics, depth limits and "looks stuck" guesses are forbidden for this decision.
- The solver uses the real feed stream, including tourists not yet visible to the player.
- The engine and solver share the same rules implementation, so the result is exact for the level's `rulesVersion`.
- A doomed state ends the run immediately in the logical sense; its visual handling follows section 6.5.

### 6.5 Loss presentation and preservation of the final board

- On any loss (immediate deadlock or early doom), any cascade animation already in progress plays out to completion first.
- The failure notice appears as a compact overlay/modal over the **upper part of the screen** (for example over the queue region), leaving the waiting row, parking area and garage visible. The player can study the final board and understand the bad move.
- The level is **not reset automatically**. The board stays frozen until the player explicitly chooses Restart (which rebuilds the initial state), or leaves via Back. Gameplay input other than Restart/Back is ignored.
- The timer stops at the logical loss outcome, not after the overlay animation. Failed runs score nothing.
- The same preservation rule applies to immediate deadlock and early doom. The compact fail modal displays “Out of valid moves” and an in-modal Restart icon (larger than the top-bar icon) with restart functionality; the board remains inspectable.

### 6.6 Auto-play / demo mode (presentation aid)

- There is no auto-play/demo icon anywhere. Auto-play triggers after **15 seconds of player idleness** on any view (level select, Vault, fresh/resolved level screens) unless a level run timer is active (running or paused; resolving/auto-finishing/vaulting also block it). Hover mouse motion does not reset the idle timer; taps, drags, wheel/key events do. While a run timer is running (the player is actually playing a level), auto-play does not trigger.
- It is controlled by the persisted Settings toggle **“Auto Play on Idle”** (`autoPlay`), which defaults to **on** on first install/migration.
- Auto-play plays level-0001 automatically from its initial state using the solver witness, without player input. It does not affect saved progress, scores or leaderboards. For tutorial clarity it highlights each garage bus with Call Frank's pulsing ring before dispatching it, plays the witness one bus at a time (auto-resolution is bypassed in demo so exits never overlap), and shows no score screen at the end (loops/restarts instead). Settings/About/Vault/Levels icon taps allow those icon actions while demo remains demo; tapping the board or Restart during demo converts the screen into a normal playable level reset to its initial state (timer idle, normal save/score/progression and Next level button active). Android Back/Escape also exits demo to level select. Demo restarts after 15 seconds of idleness when enabled.
- Demo/auto-play mode is a presentation feature for teaching the loop; it adds no gameplay rules and does not alter solvability.

### 6.7 Outcomes and scoring

- Only a win can produce a score.
- A failed run (deadlock or early doom) produces no score and stops the timer.
- The timer does not stop when the player merely pauses to think.
- Auto-resolution stops the timer when it starts (immediately when the auto-finish condition becomes true), before its animation; the auto-finish animation never reduces the score. A manually dispatched complete garage uses the 2× animation speedup while the timer keeps running until win/loss (manual win/loss stops it at that outcome).

---

## 7. Garage, exit corridors and invariants

- The garage is **exit-only**. A vehicle can only be dispatched forward out of the garage (to a free bay or into the FIFO approach lane if parking is full). It cannot move within the garage, move back to the garage, or be removed other than by dispatching it.
- The garage is a separate location from the waiting/parking area, viewed like a camera feed. Vehicles are parked chaotically at arbitrary integer angles 0–359° with oriented rectangular footprints. They can only move forward along their facing angle (or return to their spot after a visual bump); there is no grid, steering, sideways movement or recall.
- A vehicle's **exit corridor** is the straight swept path of its oriented footprint from its pose forward along its facing angle to the boundary of the garage viewport. Moving buses are blocked by other garage vehicles: any other remaining garage vehicle whose footprint intersects that swept corridor blocks it. Parked and departed vehicles never block garage vehicles.
- A vehicle is **unblocked** if and only if its forward corridor has no remaining blockers. Removing vehicles can only clear corridors, never create new blockers; blocking is static and monotonic. A corridor may contain any number of blockers; the nearest blocker drives the visual bump animation.
- There is no fixed exit gate, no parking-lot target spot and no requirement to show the route between the garage camera viewport and the parking area. A dispatched vehicle drives straight forward at its angle out of the garage viewport and reappears in orderly fashion in the parking area from a fixed side.
- **Unblocked invariant:** in every reachable state with a non-empty garage, at least one garage vehicle is unblocked. Equivalently, every non-empty subset of the initial garage vehicles contains at least one unblocked vehicle. Level validation computes this by **peeling**: repeatedly remove unblocked vehicles; if any vehicle remains, the level is invalid. With one forward corridor per vehicle this is the directed blocker graph acyclicity check; each vehicle may still have arbitrarily many blockers.
- Level validation must verify that oriented footprints, forward sweeps and flat `exitPaths` agree exactly. Footprints must lie inside the garage rectangle and must not overlap or touch. A debug overlay/debug tools may display poses, forward corridors, clear/blocked state and nearest blockers.
- The invariant applies at every point in play, including after earlier vehicles have departed. A configuration where two vehicles mutually block each other (or any blocker cycle remains) is invalid and must never ship.

---

## 8. Timer, restart and lifecycle

### 8.1 Timer

- Starts on the first legal dispatch (not on level load, setup animations or invalid taps).
- Stops on win, auto-resolution start, immediate deadlock loss or early doom loss. Auto-resolution starts as soon as the auto-finish condition becomes true (dispatch or bay-freeing departure), stopping the timer then; if the player manually empties the garage without auto-resolution, the 2× animation speedup applies while the timer continues until the normal win/loss stopping point.
- Pauses while the app is backgrounded and while the back-button confirmation dialog is open.
- Is never displayed as a countdown or running clock during play. Elapsed time is not shown on the result screen; only the time-loss penalty is displayed.
- Auto-finish animation time is not counted.
- The final score's time component is bounded and secondary (see section 9).

### 8.2 Restart

- Restart is unlimited and free.
- It rebuilds the exact initial state from the immutable level definition, resets the timer and clears all outcomes and animations.
- Restart does not skip or alter any rule.
- Restart resets the run's timer; no partial run is saved.
- Losses never reset the level automatically; Restart is always an explicit choice.

### 8.3 Leaving a level and process death

- There is no mid-level save. No progress inside an unfinished level is persisted.
- Android back button (or Escape on desktop; there is no on-screen Back button) and the Levels icon follow the active-run rule: while the hidden run timer is running (including cascades/auto-finish not yet settled) leaving opens a confirmation warning that the current run will be forfeited; confirming aborts the run/animations and returns to level select with no score; cancelling resumes. Before the first dispatch (timer not started) and after the level is fully resolved in an idle state (win score already saved or fail settled), leaving is direct with no confirmation. Modals do not freeze an active cascade: animations continue and the timer keeps running while the modal is open; the timer pauses only once the board reaches steady idle under the modal and resumes when it closes. The Vault button uses the same rule: confirmation only during an active run, otherwise it opens the Vault screen directly. Modals close when tapping outside their panel. Android Back on the Vault screen or in a dialog closes/cancels it.
- If the app goes to the background and the operating system keeps the process alive, returning resumes the in-memory run with the timer paused. If the process is killed, the unfinished run is lost.
- After a win, the result panel is modal (top-bar Restart/About/Settings remain available; Android Back leaves directly once the run is resolved). Result rows use the words `Target` (base score), `Timer` (time loss) and, when hinted, `Frank` (hint penalty), omitting the old clean-score row; total shows in the star header with a real Frank portrait assisted badge. After a loss, the compact fail notice is shown over the upper part of the screen and the board remains visible and inspectable; no gameplay action is accepted; Restart, Vault, About, Settings and Android Back remain available (Back leaves directly because the run is resolved).

---

## 9. Scoring contract

The scoring algorithm is finalized as follows and implemented in `src/app/scoring.gd` (`scoreVersion = 2`; rulesVersion is independent):

- **Base score:** derived from the level's pre-calculated exact solver state graph:
  - `ratio = losingStates / max(1, winningStates)` (from the stored exact solver metrics; final campaign proofs are generated under the locked rules — current temporary dev levels are not proof-gated in CI)
  - `baseScore = 1000 + round(1000 * ratio)`, rounded to the nearest integer (halves up).
  - Base score is fixed per level version and depends only on the offline proof, never on runtime search.
- **Time adjustment (bounded deduction):**
  - `elapsedSeconds = floor(elapsed_ms / 1000)` where the timer starts on the first legal dispatch and stops at win, loss, or auto-finish trigger.
  - `timeLoss = min(elapsedSeconds, floor(baseScore * 10 / 100))` — at most a 10% deduction for slow completion.
  - `cleanScore = max(0, baseScore - timeLoss)`.
  - Auto-finish animation time is excluded because the timer stops at trigger.
- **Call Frank hint penalty (linear, constant per call):**
  - Every **successful** Call Frank call (a proven winning action was returned and highlighted) increments the run's hint count; calls with no winning move are not charged.
  - `hintPenalty = floor(cleanScore * 10 / 100)` — fixed at 10% of the calculated clean level score (e.g. a clean score of 7356 subtracts 735 per hint).
  - `finalScore = max(0, cleanScore - hintCalls * hintPenalty)` — each hint subtracts the same amount, never below 0.
  - The run is marked hinted/assisted; clean and hinted bests are stored separately, and every clean score ranks above every hinted score for the same level.
- Failed runs score nothing. Vaulting a level produces no score, no assisted flag and no leaderboard entry; it is not a win.
- The in-play HUD never shows a running timer or counts. The result screen shows the word/number breakdown: `Target` (base score), `Timer` (time loss), and `Frank` (hint penalty, when hinted), plus the final total in the star header.
- Only the final score and identifying/version metadata are saved locally:
  - `contentHash` (canonical gameplay content hash of the level, used as the record key instead of level id/filename)
  - `score`
  - `rulesVersion`
  - `scoreVersion`
- Individual scoring factors do not need to be persisted.
- Per-level-content best score and solved status are saved locally (clean/hinted bests separate); online sync is a later, paid-edition, offline-first enhancement. Because records are keyed by `contentHash`, renumbering/retitling/re-tiering preserves progress and scores; removed levels' records remain present but are not displayed or challengeable (frozen), and content edits create a new identity/hash with fresh records.
- `saveVersion = 3` uses content-hash keys in `levels` and discrete `soundVolume`/`musicVolume` percentages in 10% steps (0, 10, …, 100); fresh-install defaults are Sound 10% / Music 20%, older 25% step values snap to the nearest 10% step, and legacy bool settings map `true`→100 / `false`→0. `fontScale` (TeX-like 0.694/0.83/1.0/1.2/1.44), `theme` (`system`/`light`/`dark`/`c64`/`zx`), `language` (`en`/`de`/`es`/`pt`), `autoPlay` (default on) and `weatherEffects` (default on) are also persisted; legacy ID-keyed records are preserved untouched as inert orphan entries during migration.

---

## 10. Explicitly out of scope for rules version 1

The following are intentionally not part of gameplay rules version 1:

- Undo, cheats, boosters, extra "special delivery" vehicles or any paid solution.
- Recall or early departure of a parked vehicle.
- Mid-level save/resume.
- Online leaderboards, accounts, cloud sync or any network requirement (later; leaderboards are planned as a paid-edition feature).
- Ads, consumable purchases, subscriptions or pay-to-win mechanics. The free/paid **editions** share these rules; at initial launch the free edition has half as many levels as paid (1:2 free:paid), and any levels generated in the future go to the paid edition first/only. Paid edition content and leaderboard gating are app/build-layer concerns covered in the implementation plan, not core gameplay rules.
- The deferred clearing-courier idea (rule-changing; not in current rules v1/v2). If ever adopted, it requires changing the win condition to "all tourists are in buses" (a new `rulesVersion`) and updating solver, witness and auto-finish semantics; see section 12.3.
- Remaining alternate themes and renderers: colour-blind/symbol-only accessibility themes, ASCII/Hack-style icon theme, and other palettes (C=64 and ZX Spectrum exact-palette themes are implemented). Logical colour IDs and theme mapping are kept separate so these can be added later.
- Cosmetic tourist facial expressions and annoyance animations.
- Landscape orientation, tablet-specific layouts, and PC/Steam/other platform builds in v1. Desktop/Steam is a later target using the same rules core.

---

## 11. Level validation checklist

A level is accepted into the game only if all checks pass under `rulesVersion`:

- [ ] Schema is valid and IDs are unique.
- [ ] `sum(capacity) == total tourists`.
- [ ] Per-colour vehicle capacity equals per-colour tourist count.
- [ ] Every colour used by tourists and vehicles is in the theme mapping and is used on both sides.
- [ ] All capacities are positive integers.
- [ ] Every vehicle has a valid facing angle (0–359°), positive length/width, and an oriented footprint lying inside the garage rectangle; footprints do not overlap or touch.
- [ ] `exitPaths` is the flat list of the exact garage vehicles whose footprints intersect the forward swept corridor; all references are valid, with no duplicates or self-references.
- [ ] Peeling removes every vehicle; at least one vehicle is unblocked in the initial state.
- [ ] The initial state does **not** satisfy the auto-finish condition (final campaign levels; current temporary dev levels may skip proof/CI gating).
- [ ] Content bands are respected: `waitingSlots` in 2–30 and `parkingBays` in 4–7 (synthetic unit fixtures may opt out; shipped levels use the tier guidance in LEVEL_FORMAT; new template specs sample overlapping per-tier `waitingSlots` ranges across 10–30: common 10–14, uncommon 12–18, rare 16–22, epic 20–26, legendary 24–30). Vehicle types/capacities match the frozen `data/vehicle_types.json`.
- [ ] Feed stream consumes every queue exactly once.
- [ ] At least one winning solution exists; the stored witness replays to a win through the exact game rules.
- [ ] The solver's stored solution count and difficulty metrics match a fresh computation.
- [ ] The level's `rulesVersion` and `contentHash` match the current solver and engine.

---

## 12. Meta features (outside core rules)

These are planned app-layer features. They do not change the core gameplay `rulesVersion` (currently `2`); they alter progression, hints and scoring only.

### 12.1 Vault (skip/archive) — definitely included

- A Vault button (bank-vault-door icon) is always in the top-left corner in every view and always opens the **Vault** screen listing vaulted levels. Its count badge is drawn whenever the vault is non-empty (including level/demo screens). Tapping it in a level opens a short warning that entering the Vault will forfeit the current level **only while an active run timer/running cascade exists**; confirming abandons the run and opens the Vault screen without adding the current level to the Vault. Before the first dispatch or after a resolved run, it opens the Vault screen directly.
- On the Level page, a separate interactive **vault-door** image (beside the Frank billboard) triggers the **vaulting** action: during an active run it shows the same forfeit warning; otherwise it starts directly. It plays a comic animation of the queue/waiting tourists being sucked into that on-page vault door, marks the level as **vaulted** (not solved), abandons the run with no score/no win/no assisted or courier flags/no leaderboard entry, and automatically loads the next non-vaulted level in the board view (level select if none). Cancelling returns to the previous mode and resumes the timer/animations. Solved levels hide the board vault door.
- A separate top-bar **Levels** button (centered between Vault and Restart when the level page is active) returns to level selection. From an active run it uses the leave-level confirmation first (forfeiting the run without vaulting); before the first dispatch, after a resolved run, from the Vault screen or from auto-play it returns directly. The shared app title line (Logophilia logo + edition short name) acts as the Home target instead of a separate Home icon: from level select/Vault it opens Home, from a level it leaves directly when idle or opens the same leave-level confirmation targeting Home during an active run (Cancel resumes the timer; Forfeit clears the run and routes Home), and from demo it exits to Home.
- A vaulted level is **not solved** and is skipped for auto-advance/next-level progression, but remains visible (dimmed, non-selectable, vault emblem bottom-right) in the level explorer category along with all other levels.
- Vaulted levels are listed in the separate **Vault** screen (Vault stays top-left/active, Levels next to it returns to level select, About/Settings stay top-right). The player can replay them at will; winning there marks the level solved normally and removes it from the Vault. The level explorer unlocks each difficulty tier from its first level (first level of every tier always playable; later levels sequential within the tier) and uses a vertically scrollable card grid; opening the explorer selects the tier containing the next playable level and scrolls that level into view, and selecting a tier scrolls that tier's next playable level into view.
- No core solver or level changes.

### 12.2 Call Frank (next-move hint) — included, score-penalised

- Call Frank is advertised by an interactive roadside billboard in the upper queue area (localized headline “Better Call Frank”, original human-sized anthropomorphic bunny-in-a-suit artwork, star −10% cost cue; no top HUD button). It can be tapped while the board is READY.
- The exact solver computes **one legal winning next move from the current state** (`Solver.next_winning_action`). Frank never auto-plays the level; he highlights the garage vehicle to tap with a temporary pulsing double-ring highlight (plus optional vibration; theme-safe shape/pulse, not hue-only) and leaves the tap to the player. Highlight/quip clear on the next input/dispatch/timeout.
- If the current state has no winning move, Frank cannot help: return no highlight and do not charge a hint (the early-doom overlay still applies).
- Each successful call raises Frank's real portrait (`frank-portrait.webp`) with a short localized quip from a rotating list, e.g. “I'm kinda busy.”, “You again?”, “You're lucky I'm between carrots.”. Quips live in `data/i18n/frank_quips.json` (current 7-quip set; English originals with German/Spanish/Portuguese fields). The quip bubble measures and wraps its text and grows its width/height responsively so longer localized quips are not clipped. The About page shows “Made with Godot”, the official Godot icon from the press kit, and vertically stacked “Godot License” (Godot Engine MIT license and CC BY 4.0 icon attribution) and “Other Licenses” (music, fonts and Font Awesome icons) buttons above Close; each opens a scrollable popover. Home also shows an encircled “?” beneath “Press > on Tape” opening a three-page instruction view (Specialists editor list chief→intern, each with a 1/3-size vehicle matching seniority—chief double-decker 24, senior long bus 16, editor coaster 12, junior minibus 8, intern car 4—and numeric capacity beneath it, six colour-wired Genres each with large genre image + 1/3-width manuscript sprite + title, and an untitled final page with Frank headshot and evenly spaced slogans including “At Logophilia, we vault bad days.”); pages support horizontal swipe and previous/next/dot paging plus Close/Back. Top-bar icons are Vault / Levels / Restart / About / Settings on the level board (Restart centered, no flag) and Vault / Levels / Flag (centered) / About / Settings on Home/explorer/Vault.
- Each successful call applies a linear score penalty of 10% of the calculated clean level score (floored, e.g. 7356 → 735 per hint; cumulative penalty capped at 0) and marks the run as hint-assisted. Clean scores always rank above hinted scores on leaderboards; hinted scores never go below zero. Local saves keep clean/hinted bests separately and the headline best prefers clean.
- Available in both editions; leaderboard separation matters in the paid edition. No level or core-rule changes; solver must expose a next-winning-action query. A hint call never dispatches, changes state or pauses the hidden timer.

### 12.3 Clearing courier — deferred, not in v1

- Calling a wildcard courier to remove waiting tourists is **not** part of rules v1.
- If revisited later, it requires a new `rulesVersion` with the win condition changed to “all tourists are in buses” (so unused/partially filled buses do not block a win), plus solver, witness, auto-finish and count checks, and a fully specified courier boarding/refill rule. It is not a no-rule-change feature.
- The Vault is the primary skip mechanism; Frank covers next-move help; no courier work is planned for the first release.
