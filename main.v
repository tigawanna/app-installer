module main

import core
import os

const app_version = $d('version', '0.1.0')
const catalog_text = $embed_file('catalog.json').to_string()

const usage = 'App Installer ${app_version}

Run it without arguments to open the window, or:

  list              show every app and its state
  install <app>     install an app, or reinstall it
  update [app]      update one app, or all of them
  uninstall <app>   remove an app; its data stays
  self-update       update this program
'

fn main() {
	catalog := core.parse_catalog(catalog_text) or { fail(err) }
	if os.args.len < 2 {
		open_window(catalog)
		return
	}
	run_command(catalog, os.args[1], os.args[2..]) or { fail(err) }
}

@[noreturn]
fn fail(problem IError) {
	eprintln('error: ${problem.msg()}')
	exit(1)
}

fn run_command(catalog core.Catalog, command string, arguments []string) ! {
	match command {
		'list' {
			mut checks := []thread core.Status{}
			for app in catalog.apps {
				checks << spawn core.check(app)
			}
			for i, status in checks.wait() {
				app := catalog.apps[i]
				if status.problem != '' {
					eprintln('${app.id}: ${status.problem}')
				}
				println('${app.id:-16} ${status.kind:-14} installed=${status.installed:-8} latest=${status.latest.version}')
			}
		}
		'install' {
			app := catalog.find(arguments[0] or { return error('install which app?') })!
			install_app(app)!
		}
		'update' {
			apps := if arguments.len > 0 { [catalog.find(arguments[0])!] } else { catalog.apps }
			for app in apps {
				if core.check(app).kind == .outdated {
					install_app(app)!
				} else {
					println('${app.name}: nothing to update')
				}
			}
		}
		'uninstall' {
			app := catalog.find(arguments[0] or { return error('uninstall which app?') })!
			core.uninstall(app)!
			println('Removed ${app.name}. Its documents and settings are still there.')
		}
		'self-update' {
			if catalog.self.repo == '' {
				return error('this build has no release repository yet (catalog.json, "self")')
			}
			version := core.update_self(catalog.self, app_version, core.new_job(print_progress))!
			println(if version == '' { 'Already up to date.' } else { '\nUpdated to ${version}.' })
		}
		'version', '--version' {
			println(app_version)
		}
		else {
			print(usage)
			if command !in ['help', '--help', '-h'] {
				exit(2)
			}
		}
	}
}

fn install_app(app core.AppInfo) ! {
	if !core.supported() {
		return error('there are no builds for ${core.platform_name()}')
	}
	status := core.check(app)
	if status.problem != '' {
		return error(status.problem)
	}
	if status.latest.version == '' {
		return error('${app.name} has no build for ${core.platform_name()}')
	}
	if status.kind == .managed {
		return error('${app.name} was installed by your package manager (${status.path}); update it there')
	}
	core.install(app, status.latest, core.new_job(print_progress))!
	println('\nInstalled ${app.name} ${status.latest.version}')
	missing := core.missing_libraries(core.check(app).path)
	if missing.len > 0 {
		println('It will not open until these libraries are installed: ${missing.join(', ')}')
	}
}

fn print_progress(done u64, total u64) {
	print('\rDownloading ${f64(done) / 1048576:.1f} of ${f64(total) / 1048576:.1f} MB')
	flush_stdout()
}
