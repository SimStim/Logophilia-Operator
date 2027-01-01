extends RefCounted
## Pure presentation layout math for the level board (no gameplay rules).
## Shared by BoardView and headless calibration tests/tools.
##
## Terminal layout: all parking platforms sit in ONE horizontal
## row, each angled at 45 degrees (buses nose-in pointing upper-left, heading
## 225 in screen coordinates). A drive lane below the platforms carries
## arriving buses from the right and full buses reverse out before leaving
## to the left. Vehicle display sizes in the terminal are independent of the
## garage camera feed scale.

const TERMINAL_HEADING_DEG: float = 225.0
const TERMINAL_ENTRY_HEADING_DEG: float = 180.0
const TERMINAL_EXIT_HEADING_DEG: float = 180.0
const TERMINAL_ANGLE_RAD: float = PI * 0.25
## Widest/longest frozen bus footprint is the double-decker (330 x 110). The
## approach lane targets that width +25% so a single bus fits vertically.
const MAX_BUS_LENGTH: float = 330.0
const MAX_BUS_WIDTH: float = 110.0
const LANE_HEIGHT: float = MAX_BUS_WIDTH * 1.25
## Shared terminal/approach scale fractions: the widest frozen bus fills at
## most this fraction of the perpendicular slot pitch and platform height.
const PARKING_SLOT_WIDTH_FRACTION: float = 0.80
const PARKING_PLATFORM_HEIGHT_FRACTION: float = 0.98
## Compact terminal platform zone (fraction of board height). The reclaimed
## terminal height is added to the feed queue; the waiting row shifts down and
## the garage viewport stays in place.
const PARKING_PLATFORM_ZONE_FRACTION: float = 0.092
const PARKING_INNER_GAP_FRACTION: float = 0.25
const PARKING_INNER_GAP_MIN: float = 2.0
const PARKING_INNER_GAP_MAX: float = 4.0
## Fixed logical diameter for every feed/queue tourist: compact announcement
## tokens so more upcoming colours fit vertically; overflow stays clipped at
## the top. Waiting-row tokens are larger and fill their compact slot cells.
const QUEUE_TOKEN_DIAMETER: float = 22.0
## Small deterministic horizontal jitter for feed token visuals so instant
## vertical queue shifts are easier to perceive.
const QUEUE_TOKEN_HORIZONTAL_JITTER: float = 10.0
## Waiting row height fraction and token fill of its slot cell (leaves a small
## visible gap; slots never overlap).
const WAITING_ROW_HEIGHT_FRACTION: float = 0.0715
const WAITING_TOKEN_FILL: float = 0.94
const WAITING_SLOT_GAP_FRACTION: float = 0.006
const WAITING_SLOT_GAP_MIN: float = 2.0
const WAITING_SLOT_GAP_MAX: float = 5.0
## CRT monitor overlay art and the semi-transparent glass aperture inside it
## (texture pixels). Full top bezel restored; bottom cropped below the inset
## border so buttons/knobs are omitted, keeping the monitor mostly in its old
## band with only a small top extension over the window/lane.
const CRT_MONITOR_SIZE: Vector2 = Vector2(780.0, 690.0)
const CRT_MONITOR_APERTURE: Rect2 = Rect2(39.0, 114.0, 699.0, 529.0)
## Vertical alignment tune for the Publisher window background/layout:
## background content shifts down by WINDOW_BACKGROUND_SHIFT, parking bay
## boxes follow down by twice that amount, and the approach-lane vehicle line
## is raised slightly (8 px after the lane markings were moved up in art).
const WINDOW_BACKGROUND_SHIFT: float = 14.0
const PARKING_BOX_SHIFT: float = WINDOW_BACKGROUND_SHIFT * 2.0
const APPROACH_LANE_UP_SHIFT: float = 8.0


static func header_metrics(host_size: Vector2) -> Dictionary:
	## Shared app header: a title line (Logophilia logo + edition short name) above
	## the persistent top menu row. The header reserves the top strip so the
	## menu sits below phone notches/cutouts; the board starts below it without
	## changing its internal proportions.
	var w: float = max(1.0, host_size.x)
	var h: float = max(1.0, host_size.y)
	var margin: float = clampf(w * 0.032, 10.0, 26.0)
	var gap: float = clampf(h * 0.011, 8.0, 16.0)
	var row_h: float = clampf(h * 0.065, 40.0, 78.0)
	var title_h: float = row_h
	var menu_h: float = row_h
	var top_bar: float = title_h + menu_h
	var hud_radius: float = clampf(w * 0.048, 18.0, 30.0)
	var title_center_y: float = title_h * 0.5
	var menu_center_y: float = title_h + menu_h * 0.5
	var logo_h: float = clampf(title_h * 0.78, 26.0, 60.0)
	var title_font_size: int = int(clampf(title_h * 0.46, 18.0, 34.0))
	# Persistent achievements + leaderboard buttons sit in the top-right corner
	# on the app-name/title row (leaderboard outermost/rightmost).
	var leaderboard_center := Vector2(w - margin - hud_radius, title_center_y)
	var title_button_gap: float = clampf(w * 0.018, 6.0, 14.0)
	var achievements_center := Vector2(leaderboard_center.x - hud_radius * 2.0 - title_button_gap, title_center_y)
	var logo_rect := Rect2(margin, title_center_y - logo_h * 0.5, logo_h, logo_h)
	var title_x: float = logo_rect.end.x + clampf(w * 0.020, 8.0, 18.0)
	return {
		"w": w, "h": h, "margin": margin, "gap": gap,
		"row_h": row_h, "title_h": title_h, "menu_h": menu_h,
		"top_bar": top_bar, "hud_radius": hud_radius,
		"title_center_y": title_center_y, "menu_center_y": menu_center_y,
		"leaderboard_center": leaderboard_center,
		"achievements_center": achievements_center,
		"logo_rect": logo_rect, "title_x": title_x, "title_font_size": title_font_size,
	}


static func parking_inner_gap(gap: float) -> float:
	return clampf(gap * PARKING_INNER_GAP_FRACTION, PARKING_INNER_GAP_MIN, PARKING_INNER_GAP_MAX)


static func layout_metrics(board_size: Vector2) -> Dictionary:
	var w: float = max(1.0, board_size.x)
	var h: float = max(1.0, board_size.y)
	var header: Dictionary = header_metrics(board_size)
	var margin: float = float(header["margin"])
	var gap: float = float(header["gap"])
	var top_bar: float = float(header["top_bar"])
	var row_h: float = float(header["row_h"])
	# Cut off the top of the queue panel to make room for the title line + menu
	# row. Terminal vertical padding is compact: the reclaimed height extends
	# the feed queue, shifting the waiting row downward while keeping the
	# parking bottom and garage viewport position unchanged.
	var waiting_h: float = h * WAITING_ROW_HEIGHT_FRACTION
	var inner_gap: float = parking_inner_gap(gap)
	var platform_zone_h: float = h * PARKING_PLATFORM_ZONE_FRACTION
	var parking_h: float = platform_zone_h + inner_gap + LANE_HEIGHT
	var old_platform_h: float = h * 0.20
	var old_lane_h: float = clampf(old_platform_h * 0.18, 26.0, 52.0)
	var old_parking_h: float = old_platform_h - old_lane_h + LANE_HEIGHT
	var reclaimed: float = max(0.0, old_parking_h - parking_h) + max(0.0, gap - inner_gap)
	var queue_h: float = max(1.0, h * 0.215 - row_h + reclaimed)
	var y: float = top_bar + margin * 0.25
	var queue_rect := Rect2(margin, y, w - margin * 2.0, queue_h)
	var waiting_rect := Rect2(margin, queue_rect.end.y + gap, w - margin * 2.0, waiting_h)
	var parking_rect := Rect2(margin, waiting_rect.end.y + inner_gap, w - margin * 2.0, parking_h)
	var garage_top: float = parking_rect.end.y + gap
	var garage_rect := Rect2(margin, garage_top, w - margin * 2.0, max(1.0, h - garage_top - margin * 0.8))
	return {
		"margin": margin,
		"gap": gap,
		"top_bar": top_bar,
		"queue_rect": queue_rect,
		"waiting_rect": waiting_rect,
		"parking_rect": parking_rect,
		"garage_rect": garage_rect,
	}


static func garage_view_metrics(board_size: Vector2, garage_width: int, garage_height: int) -> Dictionary:
	var m: Dictionary = layout_metrics(board_size)
	var garage_rect: Rect2 = m["garage_rect"]
	var screen_rect: Rect2 = garage_screen_rect(garage_rect)
	var gw: int = max(1, garage_width)
	var gh: int = max(1, garage_height)
	var pad: float = clampf(min(screen_rect.size.x, screen_rect.size.y) * 0.06, 8.0, 24.0)
	var avail := Rect2(screen_rect.position + Vector2(pad, pad), screen_rect.size - Vector2(pad, pad) * 2.0)
	var scale: float = min(avail.size.x / float(gw), avail.size.y / float(gh))
	var design_size := Vector2(gw, gh) * scale
	var origin: Vector2 = screen_rect.position + (screen_rect.size - design_size) * 0.5
	return {
		"rect": garage_rect,
		"screen_rect": screen_rect,
		"scale": scale,
		"origin": origin,
		"design_size": design_size,
	}


static func garage_monitor_rect(garage_rect: Rect2) -> Rect2:
	## Full monitor art, bottom-aligned to garage_rect and width-matched to it.
	## The restored top bezel makes the monitor taller than garage_rect so its
	## top sits in front of the window/approach lane instead of being cut off.
	var garage_w: float = max(1.0, garage_rect.size.x)
	var garage_h: float = max(1.0, garage_rect.size.y)
	var width_scale: float = garage_w / CRT_MONITOR_SIZE.x
	var scale: float = width_scale
	# Very wide/square hosts (rather than portrait phones) would otherwise let
	# the width-matched monitor dominate the board; fit it to the garage height.
	if garage_w > garage_h * 2.0:
		scale = minf(width_scale, garage_h / CRT_MONITOR_SIZE.y)
	var monitor_w: float = CRT_MONITOR_SIZE.x * scale
	var monitor_h: float = CRT_MONITOR_SIZE.y * scale
	var monitor_x: float = garage_rect.position.x + (garage_rect.size.x - monitor_w) * 0.5
	return Rect2(
		monitor_x,
		garage_rect.end.y - monitor_h,
		monitor_w,
		monitor_h
	)


static func garage_screen_rect(garage_rect: Rect2) -> Rect2:
	## Map the monitor art's translucent screen aperture into board space.
	var monitor_rect: Rect2 = garage_monitor_rect(garage_rect)
	var scale: float = monitor_rect.size.x / CRT_MONITOR_SIZE.x
	var pos: Vector2 = monitor_rect.position + CRT_MONITOR_APERTURE.position * scale
	return Rect2(pos, CRT_MONITOR_APERTURE.size * scale)


static func garage_next_song_radius(garage_rect: Rect2) -> float:
	var short_side: float = minf(maxf(1.0, garage_rect.size.x), maxf(1.0, garage_rect.size.y))
	return clampf(short_side * 0.04, 16.0, 28.0)


static func garage_next_song_center(garage_rect: Rect2) -> Vector2:
	## Next-track control: horizontally centered near the top of the CRT glass.
	var screen_rect: Rect2 = garage_screen_rect(garage_rect)
	var r: float = garage_next_song_radius(garage_rect)
	var top_pad: float = clampf(screen_rect.size.y * 0.025, 8.0, 18.0)
	# Keep the control in the old garage band even when the restored top bezel
	# pushes the CRT glass upward over the lane on short/wide boards.
	var top_y: float = maxf(screen_rect.position.y, garage_rect.position.y)
	return Vector2(
		garage_rect.position.x + garage_rect.size.x * 0.5,
		top_y + top_pad + r
	)


static func garage_next_song_rect(garage_rect: Rect2) -> Rect2:
	var center: Vector2 = garage_next_song_center(garage_rect)
	var hit_r: float = garage_next_song_radius(garage_rect) * 1.2
	return Rect2(center - Vector2(hit_r, hit_r), Vector2(hit_r, hit_r) * 2.0)


static func garage_vehicle_visual_rect(
	pose_x: int,
	pose_y: int,
	pose_angle: int,
	length: int,
	width: int,
	garage_metrics: Dictionary
) -> Dictionary:
	var scale: float = float(garage_metrics.get("scale", 1.0))
	var origin: Vector2 = garage_metrics.get("origin", Vector2.ZERO)
	var center: Vector2 = origin + Vector2(float(pose_x), float(pose_y)) * scale
	var dims := Vector2(float(length), float(width)) * scale
	return {
		"center": center,
		"size": dims.max(Vector2(4.0, 4.0)),
		"angle": float(pose_angle),
	}


static func parking_bay_layout(parking_rect: Rect2, parking_bays: int, gap: float) -> Dictionary:
	## Single horizontal row of angled platforms above a drive lane.
	var p: int = max(1, parking_bays)
	var lane_h: float = minf(LANE_HEIGHT, maxf(1.0, parking_rect.size.y - 1.0))
	var platform_h: float = max(1.0, parking_rect.size.y - lane_h)
	var bay_w: float = (parking_rect.size.x - gap * float(p - 1)) / float(p)
	var lane_gap: float = parking_inner_gap(gap)
	var platform_zone_h: float = max(1.0, platform_h - lane_gap)
	return {
		"rows": 1,
		"cols": p,
		"row_gap": 0.0,
		"row_h": platform_zone_h,
		"bay_w": bay_w,
		"pitch": bay_w + gap,
		"lane_h": lane_h,
		"lane_gap": lane_gap,
		"platform_h": platform_h,
		"platform_zone_h": platform_zone_h,
		"row_counts": [p],
		"slot_angle_deg": TERMINAL_HEADING_DEG,
	}


static func parking_lane_rect(parking_rect: Rect2, parking_bays: int, gap: float) -> Rect2:
	var info: Dictionary = parking_bay_layout(parking_rect, parking_bays, gap)
	var lane_h: float = float(info["lane_h"])
	return Rect2(parking_rect.position.x + 4.0, parking_rect.end.y - lane_h, parking_rect.size.x - 8.0, lane_h)


static func parking_lane_center_y(parking_rect: Rect2, parking_bays: int, gap: float) -> float:
	return parking_lane_rect(parking_rect, parking_bays, gap).get_center().y - APPROACH_LANE_UP_SHIFT


static func parking_bay_rect(parking_rect: Rect2, parking_bays: int, gap: float, bay: int) -> Rect2:
	var info: Dictionary = parking_bay_layout(parking_rect, parking_bays, gap)
	var p: int = max(1, parking_bays)
	var safe_bay: int = clampi(bay, 0, p - 1)
	var bay_w: float = float(info["bay_w"])
	var x: float = parking_rect.position.x + float(safe_bay) * (bay_w + gap)
	var zone_h: float = float(info["platform_zone_h"])
	return Rect2(x, parking_rect.position.y + PARKING_BOX_SHIFT, bay_w, zone_h)


static func parking_platform_center(parking_rect: Rect2, parking_bays: int, gap: float, bay: int) -> Vector2:
	var bay_rect: Rect2 = parking_bay_rect(parking_rect, parking_bays, gap, bay)
	return bay_rect.get_center()


static func parking_platform_slot_size(parking_rect: Rect2, parking_bays: int, gap: float, bay: int) -> Vector2:
	## Visual platform marking size (length along heading, then width).
	var info: Dictionary = parking_bay_layout(parking_rect, parking_bays, gap)
	var zone_h: float = float(info["platform_zone_h"])
	var pitch: float = float(info["pitch"])
	var perp_space: float = pitch * sin(TERMINAL_ANGLE_RAD)
	var slot_w: float = max(14.0, perp_space * 0.86)
	var slot_l: float = max(34.0, zone_h * sqrt(2.0) - slot_w)
	# Keep the rotated bounding box inside the platform zone vertically.
	var max_vert: float = zone_h * 0.96
	var vert_box: float = (slot_l + slot_w) / sqrt(2.0)
	if vert_box > max_vert and vert_box > 0.0:
		var factor: float = max_vert / vert_box
		slot_l *= factor
		slot_w *= factor
	# Let slots be a bit wider than the actual bus for a visible platform edge.
	return Vector2(slot_l, slot_w)


static func parking_platform_polygon(parking_rect: Rect2, parking_bays: int, gap: float, bay: int, inset: float = 0.0) -> PackedVector2Array:
	var center: Vector2 = parking_platform_center(parking_rect, parking_bays, gap, bay)
	var slot: Vector2 = parking_platform_slot_size(parking_rect, parking_bays, gap, bay)
	var hl: float = max(1.0, slot.x * 0.5 - inset)
	var hw: float = max(1.0, slot.y * 0.5 - inset)
	var ang: float = deg_to_rad(TERMINAL_HEADING_DEG)
	var fx := Vector2(cos(ang), sin(ang))
	var fy := Vector2(-sin(ang), cos(ang))
	var pts: PackedVector2Array = PackedVector2Array([
		center + fx * hl + fy * hw,
		center + fx * hl - fy * hw,
		center - fx * hl - fy * hw,
		center - fx * hl + fy * hw,
	])
	return pts


static func parking_vehicle_scale(parking_rect: Rect2, parking_bays: int, gap: float) -> float:
	## One shared scale for every approaching/parked/departing vehicle in the
	## level. The parking-slot pitch shrinks as the level has more bays, so the
	## ratio is anchored on the widest frozen bus (double-decker width 110):
	## every vehicle keeps its real relative footprint (a car stays much smaller
	## than a double-decker) while the widest one still fits its slot with
	## padding. A single shared minimum also guards the rotated vertical
	## platform envelope and the screen edges for the worst-case bay so all
	## bays agree.
	var info: Dictionary = parking_bay_layout(parking_rect, parking_bays, gap)
	var zone_h: float = float(info["platform_zone_h"])
	var pitch: float = float(info["pitch"])
	var perp_space: float = pitch * sin(TERMINAL_ANGLE_RAD)
	var max_width: float = max(8.0, perp_space * PARKING_SLOT_WIDTH_FRACTION)
	var width_ratio: float = max_width / MAX_BUS_WIDTH
	var rotated_max_sum: float = MAX_BUS_LENGTH + MAX_BUS_WIDTH
	var vertical_ratio: float = (zone_h * PARKING_PLATFORM_HEIGHT_FRACTION * sqrt(2.0)) / rotated_max_sum
	var screen_w: float = parking_rect.size.x + 2.0 * parking_rect.position.x
	var screen_ratio: float = INF
	var p: int = max(1, parking_bays)
	for bay in range(p):
		var center: Vector2 = parking_platform_center(parking_rect, p, gap, bay)
		# Keep the rotated widest bus on-screen horizontally (symmetric board margins).
		var max_half_x: float = max(4.0, min(center.x - 2.0, screen_w - center.x - 2.0))
		screen_ratio = min(screen_ratio, (max_half_x * 2.0 * sqrt(2.0)) / rotated_max_sum)
	if not is_finite(screen_ratio):
		screen_ratio = width_ratio
	return max(0.02, min(width_ratio, min(vertical_ratio, screen_ratio)))


static func parking_vehicle_visual(parking_rect: Rect2, parking_bays: int, gap: float, bay: int, footprint: Vector2i) -> Dictionary:
	## Returns {center, size, angle, heading_deg, bay_center} for a parked bus.
	## All footprints use the one shared level scale from
	## parking_vehicle_scale(), preserving true relative vehicle sizes.
	var center: Vector2 = parking_platform_center(parking_rect, parking_bays, gap, bay)
	var fp_l: float = float(max(1, footprint.x))
	var fp_w: float = float(max(1, footprint.y))
	var scale: float = parking_vehicle_scale(parking_rect, parking_bays, gap)
	var size: Vector2 = Vector2(fp_l, fp_w) * scale
	return {
		"center": center,
		"size": size.max(Vector2(4.0, 3.0)),
		"angle": TERMINAL_HEADING_DEG,
		"heading_deg": TERMINAL_HEADING_DEG,
		"bay_center": center,
	}


static func parking_vehicle_rect(parking_rect: Rect2, parking_bays: int, gap: float, bay: int, footprint: Vector2i) -> Rect2:
	## Axis-aligned bounding rectangle of the rotated terminal vehicle.
	var vis: Dictionary = parking_vehicle_visual(parking_rect, parking_bays, gap, bay, footprint)
	var center: Vector2 = vis["center"]
	var size: Vector2 = vis["size"]
	var ang: float = deg_to_rad(float(vis["angle"]))
	var ca: float = abs(cos(ang))
	var sa: float = abs(sin(ang))
	var half := Vector2(size.x * ca + size.y * sa, size.x * sa + size.y * ca) * 0.5
	return Rect2(center - half, half * 2.0)


static func queue_token_jitter(queue_index: int, token_index: int) -> float:
	## Deterministic pseudo-random offset in [-10, +10] logical px, stable per
	## original queue token so it scrolls with the token.
	var h: int = (queue_index * 73856093 + token_index * 19349663) & 0x7fffffff
	h = (h * 1103515245 + 12345) & 0x7fffffff
	var unit: float = float(h % 20001) / 20000.0
	return (unit * 2.0 - 1.0) * QUEUE_TOKEN_HORIZONTAL_JITTER


static func waiting_slot_gap(waiting_rect: Rect2) -> float:
	## Waiting-row slots are packed much tighter than main board sections; the
	## gap stays small but non-zero so neighbouring sprites never touch.
	return clampf(
		waiting_rect.size.x * WAITING_SLOT_GAP_FRACTION,
		WAITING_SLOT_GAP_MIN,
		WAITING_SLOT_GAP_MAX
	)


static func waiting_token_diameter(slot_rect: Rect2) -> float:
	return minf(slot_rect.size.x, slot_rect.size.y) * WAITING_TOKEN_FILL


static func waiting_slot_rect(waiting_rect: Rect2, waiting_slots: int, _gap: float, slot: int) -> Rect2:
	var w_count: int = max(1, waiting_slots)
	var safe_slot: int = clampi(slot, 0, w_count - 1)
	var slot_gap: float = waiting_slot_gap(waiting_rect)
	if w_count <= 14:
		var single_w: float = (waiting_rect.size.x - slot_gap * float(w_count - 1)) / float(w_count)
		return Rect2(
			waiting_rect.position.x + float(safe_slot) * (single_w + slot_gap),
			waiting_rect.position.y,
			single_w,
			waiting_rect.size.y
		)
	# More than 14 slots: split into two rows inside the same vertical space.
	var cols: int = int(ceil(float(w_count) / 2.0))
	var row_gap: float = clampf(slot_gap * 0.8, 2.0, 4.0)
	var slot_h: float = max(1.0, (waiting_rect.size.y - row_gap) / 2.0)
	var slot_w: float = max(1.0, (waiting_rect.size.x - slot_gap * float(cols - 1)) / float(cols))
	var row: int = safe_slot / cols
	var col: int = safe_slot % cols
	var row_count: int = cols if row == 0 else w_count - cols
	var centered_offset: float = float(cols - row_count) * 0.5
	return Rect2(
		waiting_rect.position.x + (float(col) + centered_offset) * (slot_w + slot_gap),
		waiting_rect.position.y + float(row) * (slot_h + row_gap),
		slot_w,
		slot_h
	)


static func queue_header_rects(queue_rect: Rect2) -> Dictionary:
	## Top row of the queue panel: 3:1 Frank billboard on the left and a square
	## interactive vault-door image on the right, both sharing one height.
	const BILLBOARD_ASPECT: float = 3.0
	var side_pad: float = clampf(queue_rect.size.x * 0.03, 6.0, 18.0)
	var gap: float = clampf(queue_rect.size.x * 0.018, 5.0, 14.0)
	var top_pad: float = clampf(queue_rect.size.y * 0.02, 4.0, 8.0)
	var post_gap: float = clampf(queue_rect.size.y * 0.06, 10.0, 16.0)
	var avail_w: float = max(1.0, queue_rect.size.x - 2.0 * side_pad - gap)
	var width_based_h: float = avail_w / (BILLBOARD_ASPECT + 1.0)
	var height_based_h: float = max(24.0, queue_rect.size.y - top_pad - post_gap - 2.0 - 90.0)
	var door_side: float = minf(width_based_h, height_based_h)
	var billboard_w: float = door_side * BILLBOARD_ASPECT
	var total_w: float = billboard_w + gap + door_side
	var x0: float = queue_rect.position.x + (queue_rect.size.x - total_w) * 0.5
	var y0: float = queue_rect.position.y + top_pad
	return {
		"billboard": Rect2(x0, y0, billboard_w, door_side),
		"vault_door": Rect2(x0 + billboard_w + gap, y0, door_side, door_side),
	}


static func queue_billboard_rect(queue_rect: Rect2) -> Rect2:
	## Interactive "Better Call Frank" billboard in the upper queue area.
	return queue_header_rects(queue_rect)["billboard"] as Rect2


static func queue_vault_door_rect(queue_rect: Rect2) -> Rect2:
	## Interactive vault-door image beside the billboard (triggers vaulting).
	return queue_header_rects(queue_rect)["vault_door"] as Rect2


static func queue_tokens_rect(queue_rect: Rect2) -> Rect2:
	## Tourist columns run the full queue panel height (just below the top
	## menu); the billboard/vault-door header simply overlaps the upper part.
	return Rect2(queue_rect.position.x, queue_rect.position.y, queue_rect.size.x, max(1.0, queue_rect.size.y - 2.0))


static func queue_column_rect(queue_rect: Rect2, queue_count: int, gap: float, queue_index: int) -> Rect2:
	var q_count: int = max(1, queue_count)
	var col_w: float = (queue_rect.size.x - gap * float(q_count - 1)) / float(q_count)
	return Rect2(
		queue_rect.position.x + float(queue_index) * (col_w + gap),
		queue_rect.position.y,
		col_w,
		queue_rect.size.y
	)
