module core

import os

fn local_app_data() string {
	return os.getenv('LOCALAPPDATA')
}

fn data_dir() string {
	return os.join_path(local_app_data(), 'AppInstaller')
}

pub fn cache_dir() string {
	return os.join_path(local_app_data(), 'AppInstaller', 'cache')
}

pub fn platform_name() string {
	return 'Windows'
}

// Windows on ARM runs the x64 builds through its own emulation.
pub fn supported() bool {
	return os.getenv('ProgramW6432') != '' || os.getenv('PROCESSOR_ARCHITECTURE') != 'x86'
}

pub fn install_dir(target Target) string {
	return os.join_path(local_app_data(), target.dir)
}

fn installed_path(app AppInfo) string {
	path := os.join_path(install_dir(app.windows), app.windows.bin)
	return if os.is_file(path) { path } else { '' }
}

fn managed_path(_ AppInfo) string {
	return ''
}

fn start_menu_link(app AppInfo) string {
	return os.join_path(os.getenv('APPDATA'), 'Microsoft', 'Windows', 'Start Menu', 'Programs',
		'${app.name}.lnk')
}

fn owned_paths(app AppInfo) []string {
	return [
		os.join_path(install_dir(app.windows), app.windows.bin),
		start_menu_link(app),
		os.join_path(os.home_dir(), 'Desktop', '${app.name}.lnk'), // from install.ps1
	]
}

fn place(app AppInfo, _ Release, download string) ![]string {
	binary := os.join_path(install_dir(app.windows), app.windows.bin)
	replace_file(download, binary) or {
		return error('could not replace ${binary}. If ${app.name} is open, close it first.')
	}
	link := start_menu_link(app)
	powershell("\$s = (New-Object -ComObject WScript.Shell).CreateShortcut(${ps_quote(link)}); " +
		'\$s.TargetPath = ${ps_quote(binary)}; \$s.Save()')!
	if app.windows.url_scheme != '' {
		key := ps_quote('HKCU:\\Software\\Classes\\${app.windows.url_scheme}')
		command := ps_quote('"${binary}" "%1"')
		powershell("\$k = ${key}; New-Item -Path \"\$k\\shell\\open\\command\" -Force | Out-Null; " +
			"Set-Item -Path \$k -Value 'URL:${app.name}'; " +
			"New-ItemProperty -Path \$k -Name 'URL Protocol' -Value '' -Force | Out-Null; " +
			'Set-Item -Path "\$k\\shell\\open\\command" -Value ${command}')!
	}
	return [binary, link]
}

fn unregister(app AppInfo) {
	if app.windows.url_scheme != '' {
		key := ps_quote('HKCU:\\Software\\Classes\\${app.windows.url_scheme}')
		powershell('Remove-Item -Path ${key} -Recurse -ErrorAction SilentlyContinue') or {}
	}
	// Only succeeds when the folder is empty, so files the app left there stay.
	os.rmdir(install_dir(app.windows)) or {}
}

fn refresh_menus() {}

fn ps_quote(text string) string {
	return "'" + text.replace("'", "''") + "'"
}

fn powershell(script string) ! {
	mut process := os.new_process(os.join_path(os.getenv('SystemRoot'), 'System32',
		'WindowsPowerShell', 'v1.0', 'powershell.exe'))
	process.set_args(['-NoProfile', '-NonInteractive', '-Command', script])
	process.set_redirect_stdio()
	process.create_no_window = true
	process.wait()
	code := process.code
	process.close()
	if code != 0 {
		return error('Windows could not create the shortcut (PowerShell exit ${code})')
	}
}

pub fn missing_libraries(_ string) []string {
	return []
}

pub fn open_app(path string) ! {
	mut process := os.new_process(path)
	process.run()
}

pub fn prefers_dark() bool {
	return false
}

fn bundle_version(_ string) string {
	return ''
}
