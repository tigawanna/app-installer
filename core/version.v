module core

// compare_versions orders 0.2.10 after 0.2.9. A pre-release such as 0.2.0-rc.1
// sorts before 0.2.0; two pre-releases of one version compare as text.
pub fn compare_versions(a string, b string) int {
	a_core, a_pre := split_version(a)
	b_core, b_pre := split_version(b)
	for i in 0 .. 3 {
		left := if i < a_core.len { a_core[i].int() } else { 0 }
		right := if i < b_core.len { b_core[i].int() } else { 0 }
		if left != right {
			return if left < right { -1 } else { 1 }
		}
	}
	if a_pre == b_pre {
		return 0
	}
	if a_pre == '' {
		return 1
	}
	if b_pre == '' {
		return -1
	}
	return if a_pre < b_pre { -1 } else { 1 }
}

fn split_version(version string) ([]string, string) {
	core_part := version.all_before('-')
	pre := if version.contains('-') { version.all_after_first('-') } else { '' }
	return core_part.split('.'), pre
}
