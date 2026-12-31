module core

import net.http
import os

// Builds that talk to a local test server override these with
// -d github_base=... and -d raw_base=...
const github_base = $d('github_base', 'https://github.com')
const raw_base = $d('raw_base', 'https://raw.githubusercontent.com')

// Release is the build of one app for this platform.
pub struct Release {
pub:
	version string
	tag     string
	url     string
	sha256  string
}

// find_releases lists the app's releases that have a build for this platform,
// newest first. It stops as soon as it has the newest one and, when a copy with
// hash `installed` is on disk, the one that copy came from.
//
// It reads the release feed and SHA256SUMS files rather than GitHub's API, which
// allows only 60 requests an hour from one address, shared by a whole office.
fn find_releases(app AppInfo, installed string) ![]Release {
	asset := app.target().asset
	mut found := []Release{}
	for tag in fetch_tags(app)! {
		// The macOS build attaches after the others, and may never arrive, so the
		// newest release can lack this platform. Fall back to the one before.
		sha256 := release_checksum(app, tag, asset) or { continue }
		found << Release{
			version: tag.all_after_first(app.tag_prefix)
			tag:     tag
			url:     asset_url(app, tag, asset)
			sha256:  sha256
		}
		if installed == '' || installed == sha256 {
			break
		}
	}
	return found
}

fn asset_url(app AppInfo, tag string, asset string) string {
	return '${github_base}/${app.repo}/releases/download/${tag}/${asset}'
}

fn fetch_tags(app AppInfo) ![]string {
	response := http.fetch(
		url:        '${github_base}/${app.repo}/releases.atom'
		user_agent: user_agent
	) or { return error('could not reach GitHub: ${err.msg()}') }
	if response.status_code != 200 {
		return error('GitHub answered ${response.status_code} for ${app.repo}')
	}
	return parse_tags(response.body, app.tag_prefix)
}

// parse_tags reads the feed's links. Drafts are not in the feed; pre-releases
// are, and are recognised by the hyphen in their version.
fn parse_tags(feed string, prefix string) []string {
	mut tags := []string{}
	for part in feed.split('/releases/tag/')[1..] {
		tag := part.all_before('"')
		if tag.starts_with(prefix) && !tag.all_after_first(prefix).contains('-') && tag !in tags {
			tags << tag
		}
	}
	tags.sort_with_compare(fn [prefix] (a &string, b &string) int {
		return compare_versions(b.all_after_first(prefix), a.all_after_first(prefix))
	})
	return tags
}

// release_checksum keeps each release's SHA256SUMS on disk, but only trusts the
// kept copy once it lists this platform: lines are added as builds finish.
fn release_checksum(app AppInfo, tag string, asset string) !string {
	kept := os.join_path(cache_dir(), app.id, '${tag}.SHA256SUMS')
	if text := os.read_file(kept) {
		if sha256 := checksum_for(text, asset) {
			return sha256
		}
	}
	text := fetch_text(asset_url(app, tag, 'SHA256SUMS'))!
	os.mkdir_all(os.dir(kept)) or {}
	os.write_file(kept, text) or {}
	return checksum_for(text, asset)
}
