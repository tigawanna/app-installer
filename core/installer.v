module core

import os
import time

pub enum Kind {
	checking      // releases are still loading
	unavailable   // no build for this platform
	not_installed
	up_to_date
	outdated
	unknown_build // installed, but not a build we published: a local or dev build
	managed       // installed by the system package manager; not ours to touch
}

pub struct Status {
pub:
	kind      Kind
	installed string // version, empty when unknown
	latest    Release
	path      string // what "Open" starts
	problem   string // why the releases could not be read
}

// check compares what is on disk with the published releases. The apps update
// themselves, so our own record can be out of date: the file's hash decides.
pub fn check(app AppInfo) Status {
	remove_stale_download(app)
	path := installed_path(app)
	sha256 := installed_sha256(path)
	mut problem := ''
	releases := find_releases(app, sha256) or {
		problem = err.msg()
		[]Release{}
	}
	latest := if releases.len > 0 { releases[0] } else { Release{} }
	if path == '' {
		managed := managed_path(app)
		kind := if managed != '' {
			Kind.managed
		} else if releases.len == 0 {
			Kind.unavailable
		} else {
			Kind.not_installed
		}
		return Status{
			kind:    kind
			latest:  latest
			path:    managed
			problem: problem
		}
	}
	version := installed_version(app, path, sha256, releases)
	kind := if version == '' {
		Kind.unknown_build
	} else if latest.version != '' && compare_versions(version, latest.version) < 0 {
		Kind.outdated
	} else {
		Kind.up_to_date
	}
	return Status{
		kind:      kind
		installed: version
		latest:    latest
		path:      path
		problem:   problem
	}
}

fn download_path(target Target) string {
	return os.join_path(install_dir(target), '.${target.asset}.download')
}

// remove_stale_download clears what a closed window or a crash left behind. A
// recent file may belong to another copy of this program, so it stays.
fn remove_stale_download(app AppInfo) {
	path := download_path(app.target())
	if os.is_file(path) && time.now().unix() - os.file_last_mod_unix(path) > 3600 {
		os.rm(path) or {}
	}
}

// installed_sha256 is empty on macOS, where the published hash covers the zip
// and not the unpacked app.
fn installed_sha256(path string) string {
	if path == '' || os.is_dir(path) {
		return ''
	}
	digests := digest_file(path) or { return '' }
	return digests.sha256
}

fn installed_version(app AppInfo, path string, sha256 string, releases []Release) string {
	$if macos {
		return bundle_version(path)
	}
	for release in releases {
		if release.sha256 == sha256 {
			return release.version
		}
	}
	record := load_state().apps[app.id] or { return '' }
	return if record.sha256 == sha256 { record.version } else { '' }
}

// install puts a release in place, or replaces the version already there. Nothing
// on disk changes until the download has been verified.
pub fn install(app AppInfo, release Release, job &Job) ! {
	target := app.target()
	os.mkdir_all(install_dir(target))!
	// Downloading into the same folder makes the final move a rename, not a copy.
	partial := download_path(target)
	defer {
		os.rm(partial) or {}
	}
	fetch_verified(app, release, partial, job)!
	job.check()!
	paths := place(app, release, partial)!
	update_state(fn [app, release, paths] (mut state State) {
		state.apps[app.id] = Installed{
			version: release.version
			sha256:  release.sha256
			paths:   paths
		}
	})!
	refresh_menus()
}

// uninstall deletes the app and its launcher. The user's documents and settings
// stay. It also handles copies put there by the apps' install.sh scripts, which
// use the same paths but leave no record.
pub fn uninstall(app AppInfo) ! {
	record := load_state().apps[app.id] or { Installed{} }
	mut paths := owned_paths(app)
	for path in record.paths {
		if path !in paths {
			paths << path
		}
	}
	for path in paths {
		if os.is_link(path) || os.is_file(path) {
			os.rm(path) or { return error('could not delete ${path}. If ${app.name} is open, close it first.') }
		} else if os.is_dir(path) && path.ends_with('.app') {
			os.rmdir_all(path)!
		}
	}
	unregister(app)
	update_state(fn [app] (mut state State) {
		state.apps.delete(app.id)
	})!
	refresh_menus()
}

// update_self replaces this program with a newer release of itself and returns
// the new version, or '' when there is none.
pub fn update_self(app AppInfo, current string, job &Job) !string {
	releases := find_releases(app, '')!
	if releases.len == 0 || compare_versions(current, releases[0].version) >= 0 {
		return ''
	}
	executable := os.executable()
	partial := executable + '.download'
	defer {
		os.rm(partial) or {}
	}
	fetch_verified(app, releases[0], partial, job)!
	os.chmod(partial, 0o755)!
	replace_file(partial, executable)!
	return releases[0].version
}

// fetch_verified downloads a release to `path` and refuses it unless it is
// exactly what was published.
fn fetch_verified(app AppInfo, release Release, path string, job &Job) ! {
	// Fetch the signature first: an unsigned release fails before the download.
	signature := if app.public_key == '' {
		''
	} else {
		fetch_text(release.url + '.sig') or {
			return error('release ${release.version} is not signed, so nothing was installed')
		}
	}
	download(release.url, path, job)!
	verify_file(path, release.sha256, app.public_key, signature)!
}
