module core

import os

fn data_home() string {
	configured := os.getenv('XDG_DATA_HOME')
	return if configured != '' { configured } else { os.join_path(os.home_dir(), '.local', 'share') }
}

fn data_dir() string {
	return os.join_path(data_home(), 'app-installer')
}

pub fn cache_dir() string {
	return os.join_path(os.cache_dir(), 'app-installer')
}

pub fn platform_name() string {
	return 'Linux ${os.uname().machine}'
}

pub fn supported() bool {
	return os.uname().machine == 'x86_64'
}

pub fn install_dir(_ Target) string {
	return os.join_path(os.home_dir(), '.local', 'bin')
}

fn installed_path(app AppInfo) string {
	path := os.join_path(install_dir(app.linux), app.linux.bin)
	return if os.is_file(path) { path } else { '' }
}

// managed_path finds a copy that a .deb put in place.
fn managed_path(app AppInfo) string {
	for folder in ['/usr/bin', '/usr/local/bin'] {
		path := os.join_path(folder, app.linux.bin)
		if os.is_file(path) {
			return path
		}
	}
	return ''
}

fn launcher_path(target Target) string {
	return os.join_path(data_home(), 'applications', '${target.app_id}.desktop')
}

fn icon_path(target Target) string {
	return os.join_path(data_home(), 'icons', 'hicolor', '512x512', 'apps', '${target.bin}.png')
}

fn owned_paths(app AppInfo) []string {
	return [
		os.join_path(install_dir(app.linux), app.linux.bin),
		launcher_path(app.linux),
		icon_path(app.linux),
	]
}

fn place(app AppInfo, release Release, download string) ![]string {
	target := app.linux
	binary := os.join_path(install_dir(target), target.bin)
	os.chmod(download, 0o755)!
	replace_file(download, binary)!
	mut paths := [binary]
	// The icon is cosmetic: failing to fetch it must not fail the install.
	icon := save_icon(app, release) or { '' }
	if icon != '' {
		paths << icon
	}
	launcher := launcher_path(target)
	os.mkdir_all(os.dir(launcher))!
	os.write_file(launcher, desktop_entry(app, binary, icon != ''))!
	paths << launcher
	return paths
}

fn save_icon(app AppInfo, release Release) !string {
	path := icon_path(app.linux)
	bytes := fetch_text('${raw_base}/${app.repo}/${release.tag}/${app.linux.icon}')!
	os.mkdir_all(os.dir(path))!
	os.write_file(path, bytes)!
	return path
}

// desktop_entry writes the launcher. Its file name must equal the app's GTK
// application ID, or the dock shows a generic icon for the running window.
fn desktop_entry(app AppInfo, binary string, has_icon bool) string {
	target := app.linux
	mut lines := ['[Desktop Entry]', 'Type=Application', 'Name=${app.name}',
		'Comment=${app.summary}',
		'Exec="${binary}" ${target.exec_arg}'.trim_space(),
		'Icon=${if has_icon { target.bin } else { 'application-x-executable' }}', 'Terminal=false',
		'Categories=${target.categories}', 'StartupWMClass=${target.wm_class}', 'StartupNotify=true']
	if target.url_scheme != '' {
		lines << 'MimeType=x-scheme-handler/${target.url_scheme};'
	}
	return lines.join('\n') + '\n'
}

fn unregister(_ AppInfo) {}

fn refresh_menus() {
	run_quietly('update-desktop-database', ['-q', os.join_path(data_home(), 'applications')])
	run_quietly('gtk-update-icon-cache', ['-q', '-t', os.join_path(data_home(), 'icons', 'hicolor')])
}

fn run_quietly(program string, arguments []string) {
	path := os.find_abs_path_of_executable(program) or { return }
	mut process := os.new_process(path)
	process.set_args(arguments)
	process.set_redirect_stdio()
	process.wait()
	process.close()
}

// missing_libraries lists shared libraries the app needs that this computer
// lacks, which is why a fresh install would not open.
pub fn missing_libraries(path string) []string {
	ldd := os.find_abs_path_of_executable('ldd') or { return [] }
	mut missing := []string{}
	for line in os.exec([ldd, path]).output.split_into_lines() {
		if line.contains('not found') {
			missing << line.trim_space().all_before(' ')
		}
	}
	return missing
}

pub fn open_app(path string) ! {
	mut process := os.new_process(path)
	process.use_pgroup = true
	process.set_work_folder(os.home_dir())
	process.run()
}

pub fn prefers_dark() bool {
	gsettings := os.find_abs_path_of_executable('gsettings') or { return false }
	return os.exec([gsettings, 'get', 'org.gnome.desktop.interface', 'color-scheme']).output.contains('dark')
}

fn bundle_version(_ string) string {
	return ''
}
