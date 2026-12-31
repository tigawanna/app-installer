module core

import encoding.hex
import crypto.sha512
import os

// Made with Go's crypto/ed25519 (Options{Hash: crypto.SHA512}), as release-sign does.
const vector_key = '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8'
const vector_signature = '69475c66e169897c34a6c6b3cc71117337953d9ab23999cf055ff8a78a779610d6571d88fc84535d4745efd20a07198c5b8d3408a444aa20bb5be752d91bbf0f'
// The same key and digest signed with plain Ed25519, which must not be accepted.
const plain_signature = 'e14a790dc1028b825945a1b180588b9dd1f50b9457bb0e07be186a4086614f6073215e73c39303cc8c4d05ed56a36faf302be5ae92efb0da4853981a64ca510d'

fn test_ed25519ph_matches_go() {
	key := hex.decode(vector_key)!
	digest := sha512.sum512('hello installer'.bytes())
	assert verify_ed25519ph(key, digest, hex.decode(vector_signature)!)!
	assert !verify_ed25519ph(key, digest, hex.decode(plain_signature)!)!
	assert !verify_ed25519ph(key, sha512.sum512('hello installes'.bytes()), hex.decode(vector_signature)!)!
	mut tampered := hex.decode(vector_signature)!
	tampered[0] ^= 1
	assert !(verify_ed25519ph(key, digest, tampered) or { false })
}

fn test_verify_file_refuses_tampering() {
	path := os.join_path(os.temp_dir(), 'app_installer_verify_test_${os.getpid()}')
	os.write_file(path, 'hello installer')!
	defer {
		os.rm(path) or {}
	}
	sha256 := digest_file(path)!.sha256
	verify_file(path, sha256, '', '')!
	os.write_file(path, 'hello installes')!
	verify_file(path, sha256, '', '') or {
		assert err.msg().contains('checksum')
		return
	}
	assert false, 'a changed file was accepted'
}

fn test_compare_versions() {
	assert compare_versions('0.2.9', '0.2.10') < 0
	assert compare_versions('1.0.0', '0.9.9') > 0
	assert compare_versions('0.2.0-rc.1', '0.2.0') < 0
	assert compare_versions('0.2.0', '0.2.0') == 0
}

fn test_parse_tags_skips_prereleases_and_other_products() {
	feed := '<link href="https://github.com/a/b/releases/tag/desktop-v0.2.9"/>
		<link href="https://github.com/a/b/releases/tag/desktop-v0.2.10"/>
		<link href="https://github.com/a/b/releases/tag/desktop-v0.3.0-rc.1"/>
		<link href="https://github.com/a/b/releases/tag/web-v9.0.0"/>'
	assert parse_tags(feed, 'desktop-v') == ['desktop-v0.2.10', 'desktop-v0.2.9']
	assert parse_tags('<feed></feed>', 'v') == []
}

fn test_checksum_for() {
	hash := 'a'.repeat(64)
	assert checksum_for('${hash}  tool-linux-amd64\n', 'tool-linux-amd64')! == hash
	assert (checksum_for('${hash}  tool-linux-amd64.sig\n', 'tool-linux-amd64') or { 'none' }) == 'none'
}

fn test_catalog_is_valid() {
	catalog := parse_catalog(os.read_file(os.join_path(@VMODROOT, 'catalog.json'))!)!
	assert catalog.apps.len > 0
	for app in catalog.apps {
		assert app.linux.app_id != '' && app.linux.bin != ''
	}
}
