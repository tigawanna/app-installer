module core

import json2

// Target says how one app is published and installed on one operating system.
// An empty asset means the app is not published there.
pub struct Target {
pub:
	asset      string // release file name
	bin        string // installed file name (Linux, Windows)
	dir        string // folder under %LOCALAPPDATA% (Windows)
	bundle     string // .app name inside the zip (macOS)
	app_id     string // GTK application ID; names the .desktop file (Linux)
	wm_class   string // StartupWMClass (Linux)
	icon       string // icon path inside the repository (Linux)
	categories string // menu categories (Linux)
	exec_arg   string // argument placeholder for the launcher, %u or %f (Linux)
	url_scheme string // link scheme the app handles, such as cravfted://
}

pub struct AppInfo {
pub:
	id         string
	name       string
	summary    string
	repo       string // owner/name on GitHub
	tag_prefix string // what precedes the version in release tags
	// Base64 Ed25519 key. When set, a release without a valid signature is refused.
	public_key string
	linux      Target
	windows    Target
	macos      Target
}

pub struct Catalog {
pub:
	self AppInfo // the installer's own releases, for updating itself
	apps []AppInfo
}

pub fn parse_catalog(text string) !Catalog {
	catalog := json2.decode[Catalog](text)!
	mut seen := map[string]bool{}
	for app in catalog.apps {
		if app.id == '' || app.name == '' || app.repo == '' || app.tag_prefix == '' {
			return error('catalog entry "${app.id}" needs an id, name, repo and tag_prefix')
		}
		if app.id in seen {
			return error('catalog lists "${app.id}" twice')
		}
		seen[app.id] = true
	}
	return catalog
}

pub fn (c Catalog) find(id string) !AppInfo {
	for app in c.apps {
		if app.id == id {
			return app
		}
	}
	return error('no app called "${id}"; run "list" to see them')
}

// target picks the entry for the computer this program runs on.
pub fn (a AppInfo) target() Target {
	$if windows {
		return a.windows
	} $else $if macos {
		return a.macos
	} $else {
		return a.linux
	}
}
