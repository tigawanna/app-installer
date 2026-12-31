module main

import core
import os
import ui

// The window. Worker threads never touch Row directly: they post changes to the
// UI thread through the dispatcher, so building the view needs no locks.

const row_height = 64.0
const row_gap = 8.0
const margin = 20.0
const header_height = 56.0
const status_height = 28.0

enum Confirm {
	none
	uninstall
	replace // overwrite a local build with the published one
}

struct Row {
	app core.AppInfo
mut:
	status  core.Status
	busy    string // what is happening, such as "Downloading"; empty when idle
	done    u64
	total   u64
	job     &core.Job = unsafe { nil }
	note    string // the outcome of the last action
	failed  bool
	confirm Confirm
}

@[heap]
struct Window {
mut:
	rows       []Row
	icons      map[string]string
	theme      Theme
	hovered    string
	started    bool
	// The user's own EGL_PLATFORM, put back once the window is up.
	egl_platform ?string
	dispatcher ui.UiDispatcher
}

struct Theme {
	page       u32
	raised     u32
	hover      u32
	border     u32
	text       u32
	muted      u32
	accent     u32
	accent_bg  u32
	on_accent  u32
	danger     u32
}

const light = Theme{
	page:      0xf6f7f9
	raised:    0xffffff
	hover:     0xeceff3
	border:    0xd5dae1
	text:      0x1b2430
	muted:     0x5d6876
	accent:    0x2458d3
	accent_bg: 0xeef3ff
	on_accent: 0xffffff
	danger:    0xb42318
}
const dark = Theme{
	page:      0x181b20
	raised:    0x20242b
	hover:     0x2a2f38
	border:    0x363c47
	text:      0xe7eaef
	muted:     0x9aa4b2
	accent:    0x7ea6ff
	accent_bg: 0x212b40
	on_accent: 0x10203f
	danger:    0xff9d94
}

const window_state = &Window{}

fn win() &Window {
	return unsafe { window_state }
}

fn open_window(catalog core.Catalog) {
	mut w := win()
	w.theme = if core.prefers_dark() { dark } else { light }
	w.icons = write_icons()
	for app in catalog.apps {
		w.rows << Row{
			app: app
		}
	}
	$if linux {
		// V draws through X11. Where the session sets EGL_PLATFORM=wayland, Mesa would
		// read the X11 connection as a Wayland one and crash.
		w.egl_platform = os.getenv_opt('EGL_PLATFORM')
		os.setenv('EGL_PLATFORM', 'x11', true)
	}
	ui.run_window_with_options(ui.WindowOptions{
		title:      'App Installer'
		width:      760
		height:     440
		min_width:  640
		min_height: 300
		app_id:     'com.tigawanna.app-installer'
	}, build, on_event)
}

// restore_environment keeps our X11 setting away from the apps that "Open" starts.
fn (w &Window) restore_environment() {
	$if linux {
		if platform := w.egl_platform {
			os.setenv('EGL_PLATFORM', platform, true)
		} else {
			os.unsetenv('EGL_PLATFORM')
		}
	}
}

// write_icons unpacks the built-in icons, because ui loads images from files.
fn write_icons() map[string]string {
	files := {
		'tangerine':      $embed_file('icons/tangerine.png').to_bytes()
		'cravfted':       $embed_file('icons/cravfted.png').to_bytes()
		'assets-toolbox': $embed_file('icons/assets-toolbox.png').to_bytes()
		'drizzle-erd':    $embed_file('icons/drizzle-erd.png').to_bytes()
	}
	folder := os.join_path(core.cache_dir(), 'icons')
	os.mkdir_all(folder) or { return {} }
	mut paths := map[string]string{}
	for id, bytes in files {
		path := os.join_path(folder, '${id}.png')
		os.write_file_array(path, bytes) or { continue }
		paths[id] = path
	}
	return paths
}

// ── Actions ─────────────────────────────────────────────────────────

fn on_event(event string) {
	mut w := win()
	if pointer := ui.parse_pointer_event(event) {
		if pointer.phase == 'enter' {
			w.hovered = pointer.action
		} else if pointer.phase == 'leave' && w.hovered == pointer.action {
			w.hovered = ''
		}
		ui.refresh()
		return
	}
	action := event.all_before(':')
	index := w.row_index(event.all_after_first(':'))
	match action {
		'refresh' {
			w.check_all()
		}
		'update-all' {
			for i, row in w.rows {
				if row.status.kind == .outdated && row.busy == '' {
					w.start_install(i)
				}
			}
		}
		else {
			if index < 0 {
				return
			}
			w.row_action(action, index)
		}
	}
	ui.refresh()
}

fn (w &Window) row_index(id string) int {
	for i, row in w.rows {
		if row.app.id == id {
			return i
		}
	}
	return -1
}

fn (mut w Window) row_action(action string, index int) {
	match action {
		'install' {
			w.start_install(index)
		}
		'open' {
			w.rows[index].note = ''
			core.open_app(w.rows[index].status.path) or {
				w.rows[index].note = err.msg()
				w.rows[index].failed = true
			}
		}
		'stop' {
			if w.rows[index].job != unsafe { nil } {
				w.rows[index].job.stop()
				w.rows[index].busy = 'Stopping'
			}
		}
		'uninstall' {
			w.rows[index].confirm = .uninstall
		}
		'replace' {
			w.rows[index].confirm = .replace
		}
		'cancel' {
			w.rows[index].confirm = .none
		}
		'confirm' {
			choice := w.rows[index].confirm
			w.rows[index].confirm = .none
			if choice == .uninstall {
				w.start_uninstall(index)
			} else if choice == .replace {
				w.start_install(index)
			}
		}
		else {}
	}
}

fn (mut w Window) check_all() {
	for i, row in w.rows {
		if row.busy == '' {
			w.rows[i].note = ''
			w.start_check(i)
		}
	}
}

fn (mut w Window) start_check(index int) {
	w.rows[index].busy = 'Checking'
	app := w.rows[index].app
	dispatcher := w.dispatcher
	spawn fn [index, app, dispatcher] () {
		status := core.check(app)
		dispatcher.post(fn [index, status] () {
			mut w := win()
			w.rows[index].busy = ''
			w.rows[index].status = status
		})
	}()
}

fn (mut w Window) start_install(index int) {
	app := w.rows[index].app
	release := w.rows[index].status.latest
	dispatcher := w.dispatcher
	job := core.new_job(fn [index, dispatcher] (done u64, total u64) {
		dispatcher.post(fn [index, done, total] () {
			mut w := win()
			w.rows[index].done = done
			w.rows[index].total = total
		})
	})
	w.rows[index].busy = 'Downloading'
	w.rows[index].done = 0
	w.rows[index].total = 0
	w.rows[index].job = job
	w.rows[index].note = ''
	spawn fn [index, app, release, dispatcher, job] () {
		mut note := 'Installed ${release.version}'
		mut failed := false
		core.install(app, release, job) or {
			failed = !job.is_stopped()
			note = if failed { sentence(err.msg()) } else { 'Stopped. Nothing was changed.' }
		}
		status := core.check(app)
		if note.starts_with('Installed') {
			missing := core.missing_libraries(status.path)
			if missing.len > 0 {
				failed = true
				note = 'Installed, but it needs ${missing[..int_min(missing.len, 2)].join(', ')} to open'
			}
		}
		dispatcher.post(fn [index, status, note, failed] () {
			finish(index, status, note, failed)
		})
	}()
}

fn (mut w Window) start_uninstall(index int) {
	app := w.rows[index].app
	dispatcher := w.dispatcher
	w.rows[index].busy = 'Uninstalling'
	w.rows[index].note = ''
	spawn fn [index, app, dispatcher] () {
		mut note := 'Uninstalled. Your documents and settings are still there.'
		mut failed := false
		core.uninstall(app) or {
			note = sentence(err.msg())
			failed = true
		}
		status := core.check(app)
		dispatcher.post(fn [index, status, note, failed] () {
			finish(index, status, note, failed)
		})
	}()
}

fn finish(index int, status core.Status, note string, failed bool) {
	mut w := win()
	w.rows[index].busy = ''
	w.rows[index].job = unsafe { nil }
	w.rows[index].status = status
	w.rows[index].note = note
	w.rows[index].failed = failed
}

fn sentence(text string) string {
	return if text == '' { text } else { text[..1].to_upper() + text[1..] }
}

fn megabytes(bytes u64) string {
	return '${f64(bytes) / 1048576:.1f}'
}

// ── View ────────────────────────────────────────────────────────────

fn build() ui.Element {
	mut w := win()
	if !w.started {
		// The dispatcher belongs to the window, which exists from the first build.
		w.started = true
		w.restore_environment()
		w.dispatcher = ui.ui_dispatcher()
		w.check_all()
	}
	frame := ui.bounds()
	list_height := frame.height - header_height - status_height
	mut rows := []ui.Element{}
	for i in 0 .. w.rows.len {
		rows << w.row_view(i, frame.width - 2 * margin, 4 + f64(i) * (row_height + row_gap))
	}
	content_height := 4 + f64(w.rows.len) * (row_height + row_gap) + 8
	return ui.screen(w.theme.page, [
		w.header_view(frame.width),
		ui.scroll('apps', ui.rect(0, header_height, frame.width, list_height), w.theme.page, [
			ui.view('app-list', ui.rect(margin, 0, frame.width - 2 * margin, content_height), clear_box,
				rows),
		]),
		w.status_view(frame),
	])
}

const clear_box = ui.BoxStyle{
	transparent: true
}

fn (w &Window) header_view(width f64) ui.Element {
	updates := w.rows.filter(it.status.kind == .outdated && it.busy == '').len
	mut children := [
		ui.label('title', 'Apps', ui.rect(margin, 14, 200, 28), ui.TextStyle{
			color: w.theme.text
			size:  13
			bold:  true
		}),
	]
	if updates > 1 {
		children << w.button('update-all', 'Update all ${updates}', width - margin, 13, .primary)
	}
	return ui.view('header', ui.rect(0, 0, width, header_height), clear_box, children)
}

fn (w &Window) row_view(index int, width f64, y f64) ui.Element {
	row := w.rows[index]
	id := row.app.id
	installed := row.status.kind in [.up_to_date, .outdated, .unknown_build, .managed]
	hovered := w.hovered == 'row:${id}'
	border := if row.status.kind == .outdated || hovered { w.theme.accent } else { w.theme.border }
	mut children := [
		w.icon_view(row.app),
		ui.label('name:${id}', row.app.name, ui.rect(62, 11, 200, 20), ui.TextStyle{
			color: w.theme.text
			size:  10.5
			bold:  true
		}),
	]
	buttons := w.row_buttons(row, width)
	mut left_edge := width - 12
	for button in buttons {
		if button.frame.x < left_edge {
			left_edge = button.frame.x
		}
	}
	text_width := left_edge - 62 - 12
	version := version_text(row)
	if version != '' {
		name_width := ui.measure_layout_text(row.app.name, ui.TextStyle{ size: 10.5, bold: true },
			400) or { ui.LayoutSize{ width: 100 } }
		x := 62 + name_width.width + 10
		children << ui.label('version:${id}', version, ui.rect(x, 11, left_edge - x - 8, 20), ui.TextStyle{
			color: if row.status.kind == .outdated { w.theme.accent } else { w.theme.muted }
			size:  9
		})
	}
	detail, is_problem := detail_text(row)
	children << ui.label('detail:${id}', detail, ui.rect(62, 32, text_width, 20), ui.TextStyle{
		color: if is_problem { w.theme.danger } else { w.theme.muted }
		size:  9
	})
	children << buttons
	if row.busy == 'Downloading' && row.total > 0 {
		filled := (width - 2) * f64(row.done) / f64(row.total)
		children << ui.view('progress:${id}', ui.rect(1, row_height - 4, filled, 3), ui.BoxStyle{
			bg: w.theme.accent
		}, [])
	}
	return ui.with_hover(ui.view('row:${id}', ui.rect(0, y, width, row_height), ui.BoxStyle{
		bg:            if row.status.kind == .outdated {
			w.theme.accent_bg
		} else if installed {
			w.theme.raised
		} else {
			w.theme.page
		}
		radius:        8
		border_color:  border
		border_left:   1
		border_top:    1
		border_right:  1
		border_bottom: 1
	}, children))
}

fn (w &Window) icon_view(app core.AppInfo) ui.Element {
	frame := ui.rect(14, 14, 36, 36)
	path := w.icons[app.id] or { '' }
	if path != '' {
		return ui.image('icon:${app.id}', path, frame)
	}
	return ui.view('icon:${app.id}', frame, ui.BoxStyle{ bg: w.theme.hover, radius: 8 }, [
		ui.label('letter:${app.id}', app.name[..1], ui.rect(0, 0, 36, 36), ui.TextStyle{
			color: w.theme.muted
			size:  13
			bold:  true
			align: .center
		}),
	])
}

fn version_text(row Row) string {
	return match row.status.kind {
		.up_to_date { row.status.installed }
		.outdated { '${row.status.installed} → ${row.status.latest.version}' }
		.unknown_build { 'Local build' }
		.not_installed { row.status.latest.version }
		else { '' }
	}
}

fn detail_text(row Row) (string, bool) {
	if row.busy == 'Downloading' {
		if row.total == 0 {
			return 'Starting the download…', false
		}
		if row.done >= row.total {
			return 'Checking the download…', false
		}
		return '${megabytes(row.done)} of ${megabytes(row.total)} MB', false
	}
	if row.busy != '' {
		return '${row.busy}…', false
	}
	match row.confirm {
		.uninstall { return 'Remove the app? Your documents and settings stay.', false }
		.replace { return 'Replace your local build with ${row.status.latest.version}?', false }
		.none {}
	}
	if row.note != '' {
		return row.note, row.failed
	}
	if row.status.problem != '' {
		return sentence(row.status.problem), true
	}
	if row.status.kind == .unavailable {
		return 'Not published for ${core.platform_name()} yet', false
	}
	if row.status.kind == .managed {
		return 'Installed by your package manager; update it there', false
	}
	return row.app.summary, false
}

fn (w &Window) row_buttons(row Row, width f64) []ui.Element {
	id := row.app.id
	mut specs := [][]string{} // action, caption, style; from right to left
	if row.busy == 'Downloading' {
		specs << ['stop', 'Stop', 'plain']
	} else if row.busy != '' {
		return []
	} else if row.confirm != .none {
		specs << if row.confirm == .uninstall {
			['confirm', 'Uninstall', 'danger']
		} else {
			['confirm', 'Replace', 'primary']
		}
		specs << ['cancel', 'Cancel', 'plain']
	} else {
		match row.status.kind {
			.not_installed {
				specs << ['install', 'Install', 'primary']
			}
			.outdated {
				specs << ['install', 'Update', 'primary']
				specs << ['open', 'Open', 'plain']
				specs << ['uninstall', 'Uninstall', 'ghost']
			}
			.up_to_date {
				specs << ['open', 'Open', 'plain']
				specs << ['uninstall', 'Uninstall', 'ghost']
			}
			.unknown_build {
				specs << ['open', 'Open', 'plain']
				if row.status.latest.version != '' {
					specs << ['replace', 'Replace', 'ghost']
				}
				specs << ['uninstall', 'Uninstall', 'ghost']
			}
			.managed {
				specs << ['open', 'Open', 'plain']
			}
			else {}
		}
	}
	mut right := width - 12
	mut buttons := []ui.Element{}
	for spec in specs {
		style := match spec[2] {
			'primary' { ButtonStyle.primary }
			'danger' { ButtonStyle.danger }
			'ghost' { ButtonStyle.ghost }
			else { ButtonStyle.plain }
		}
		button := w.button('${spec[0]}:${id}', spec[1], right, 17, style)
		buttons << button
		right = button.frame.x - 6
	}
	return buttons
}

enum ButtonStyle {
	primary
	plain
	ghost
	danger
}

// button is placed by its right edge, so rows line up on the right.
fn (w &Window) button(id string, caption string, right f64, y f64, style ButtonStyle) ui.Element {
	text_size := ui.measure_layout_text(caption, ui.TextStyle{ size: 9.5 }, 400) or {
		ui.LayoutSize{
			width: f64(caption.len) * 8
		}
	}
	width := text_size.width + 24
	hovered := w.hovered == id
	background := match style {
		.primary { w.theme.accent }
		.danger { w.theme.danger }
		.plain { if hovered { w.theme.hover } else { w.theme.raised } }
		.ghost { w.theme.hover }
	}
	foreground := match style {
		.primary { w.theme.on_accent }
		.danger { w.theme.page }
		.plain { w.theme.text }
		.ghost { w.theme.muted }
	}
	edge := if style == .plain { 1.0 } else { 0.0 }
	return ui.with_hover(ui.Element{
		...ui.button(id, caption, ui.rect(right - width, y, width, 30), ui.BoxStyle{
			bg:            background
			transparent:   style == .ghost && !hovered
			opacity:       if hovered && style in [.primary, .danger] { 0.88 } else { 1.0 }
			radius:        6
			border_color:  w.theme.border
			border_left:   edge
			border_top:    edge
			border_right:  edge
			border_bottom: edge
		}, ui.TextStyle{
			color: foreground
			size:  9.5
			align: .center
		})
		cursor: ui.cursor_pointing_hand
	})
}

fn (w &Window) status_view(frame ui.Rect) ui.Element {
	return ui.view('status', ui.rect(0, frame.height - status_height, frame.width, status_height), ui.BoxStyle{
		bg:           w.theme.raised
		border_color: w.theme.border
		border_top:   1
	}, [
		ui.label('activity', w.activity(), ui.rect(margin, 0, frame.width - 140, status_height), ui.TextStyle{
			color: w.theme.muted
			size:  8.5
		}),
		ui.with_hover(ui.Element{
			...ui.button('refresh', 'Refresh', ui.rect(frame.width - margin - 60, 3, 68, 22), ui.BoxStyle{
				bg:          w.theme.hover
				transparent: w.hovered != 'refresh'
				radius:      4
			}, ui.TextStyle{
				color: w.theme.muted
				size:  8.5
				align: .center
			})
			cursor: ui.cursor_pointing_hand
		}),
	])
}

// activity sums up the work in progress in one line, or says where apps go.
fn (w &Window) activity() string {
	downloading := w.rows.filter(it.busy == 'Downloading')
	if downloading.len > 0 {
		mut done := u64(0)
		mut total := u64(0)
		for row in downloading {
			done += row.done
			total += row.total
		}
		percent := if total > 0 { ' ${done * 100 / total}%' } else { '' }
		more := if downloading.len > 1 { ' +${downloading.len - 1}' } else { '' }
		return 'Downloading ${downloading[0].app.name}${more}${percent}'
	}
	if w.rows.any(it.busy == 'Checking') {
		return 'Checking for updates…'
	}
	mut folder := core.install_dir(w.rows[0].app.target())
	$if windows {
		folder = os.dir(folder) // each app has its own folder in there
	}
	folder = folder.replace(os.home_dir(), '~')
	return '${core.platform_name()} · apps go in ${folder}'
}
