module core

import os

fn data_dir() string {
	return os.join_path(os.home_dir(), 'Library', 'Application Support', 'app-installer')
}

pub fn cache_dir() string {
	return os.join_path(os.home_dir(), 'Library', 'Caches', 'app-installer')
}

pub fn platform_name() string {
	return 'macOS ${os.uname().machine}'
}

// The published builds are universal: Intel and Apple silicon.
pub fn supported() bool {
	return true
}

pub fn install_dir(_ Target) string {
	return os.join_path(os.home_dir(), 'Applications')
}

fn bundle_path(app AppInfo) string {
	return os.join_path(install_dir(app.macos), app.macos.bundle)
}

fn installed_path(app AppInfo) string {
	return if os.is_dir(bundle_path(app)) { bundle_path(app) } else { '' }
}

fn managed_path(app AppInfo) string {
	path := os.join_path('/Applications', app.macos.bundle)
	return if os.is_dir(path) { path } else { '' }
}

fn owned_paths(app AppInfo) []string {
	return [bundle_path(app)]
}

fn place(app AppInfo, _ Release, download string) ![]string {
	bundle := bundle_path(app)
	staging := os.join_path(install_dir(app.macos), '.${app.id}.unpacked')
	os.rmdir_all(staging) or {}
	defer {
		os.rmdir_all(staging) or {}
	}
	// ditto keeps the permissions and signature that a plain unzip can lose.
	result := os.exec(['/usr/bin/ditto', '-x', '-k', download, staging])
	if result.exit_code != 0 {
		return error('could not unpack ${app.name}: ${result.output.trim_space()}')
	}
	os.rmdir_all(bundle) or {}
	os.rename(os.join_path(staging, app.macos.bundle), bundle)!
	return [bundle]
}

fn unregister(_ AppInfo) {}

fn refresh_menus() {}

pub fn missing_libraries(_ string) []string {
	return []
}

pub fn open_app(path string) ! {
	result := os.exec(['/usr/bin/open', path])
	if result.exit_code != 0 {
		return error(result.output.trim_space())
	}
}

pub fn prefers_dark() bool {
	return os.exec(['/usr/bin/defaults', 'read', '-g', 'AppleInterfaceStyle']).output.contains('Dark')
}

fn bundle_version(path string) string {
	plist := os.join_path(path, 'Contents', 'Info')
	result := os.exec(['/usr/bin/defaults', 'read', plist, 'CFBundleShortVersionString'])
	return if result.exit_code == 0 { result.output.trim_space() } else { '' }
}
