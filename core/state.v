module core

import json2
import os
import sync

// Installed is what this program wrote for one app. Uninstalling deletes exactly
// these paths and nothing else.
pub struct Installed {
pub:
	version string
	sha256  string
	paths   []string
}

struct State {
mut:
	apps map[string]Installed
}

const state_lock = sync.new_mutex()

fn state_path() string {
	return os.join_path(data_dir(), 'installed.json')
}

fn load_state() State {
	return json2.decode[State](os.read_file(state_path()) or { '{}' }) or { State{} }
}

fn update_state(change fn (mut state State)) ! {
	mut lock_ := unsafe { state_lock }
	lock_.lock()
	defer {
		lock_.unlock()
	}
	mut state := load_state()
	change(mut state)
	os.mkdir_all(os.dir(state_path()))!
	// Write beside, then rename: a crash cannot leave half a file.
	partial := state_path() + '.new'
	os.write_file(partial, json2.encode(state, prettify: true))!
	replace_file(partial, state_path())!
}

// replace_file moves a finished file over an old one in a single step. Windows
// cannot overwrite a running .exe but can rename it, so there the old file steps
// aside first and is deleted now or on the next run.
fn replace_file(source string, target string) ! {
	$if windows {
		aside := target + '.old'
		os.rm(aside) or {}
		if os.exists(target) {
			os.rename(target, aside)!
		}
		os.rename(source, target) or {
			os.rename(aside, target) or {}
			return err
		}
		os.rm(aside) or {}
	} $else {
		os.rename(source, target)!
	}
}
