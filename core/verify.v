module core

import crypto.ed25519.internal.edwards25519
import crypto.sha256
import crypto.sha512
import crypto.subtle
import encoding.base64
import os

const chunk_size = 1 << 20

// RFC 8032 prefix for Ed25519ph with an empty context: the domain string, then
// phflag = 1, then context length = 0. The apps' release-sign tool and the Wails
// updater both use this variant, which V's ed25519 module does not offer.
const ed25519ph_prefix = 'SigEd25519 no Ed25519 collisions'.bytes()

struct FileDigests {
	sha256 string
	sha512 []u8
}

// digest_file hashes in chunks, so a 60 MB app never sits in memory whole.
fn digest_file(path string) !FileDigests {
	mut file := os.open(path)!
	defer {
		file.close()
	}
	mut short := sha256.new()
	mut long := sha512.new()
	mut buffer := []u8{len: chunk_size}
	for {
		count := file.read(mut buffer) or {
			if err is os.Eof {
				break
			}
			return err
		}
		if count == 0 {
			break
		}
		short.write(buffer[..count])!
		long.write(buffer[..count])!
	}
	return FileDigests{
		sha256: short.sum([]u8{}).hex()
		sha512: long.sum([]u8{})
	}
}

// verify_ed25519ph checks a signature made over a SHA-512 digest.
pub fn verify_ed25519ph(public_key []u8, digest []u8, signature []u8) !bool {
	if public_key.len != 32 || digest.len != 64 {
		return error('bad key or digest length')
	}
	if signature.len != 64 || signature[63] & 224 != 0 {
		return false
	}
	mut key_point := edwards25519.Point{}
	key_point.set_bytes(public_key)!
	mut hash := sha512.new()
	hash.write(ed25519ph_prefix)!
	hash.write([u8(1), 0])!
	hash.write(signature[..32])!
	hash.write(public_key)!
	hash.write(digest)!
	mut challenge := edwards25519.new_scalar()
	challenge.set_uniform_bytes(hash.sum([]u8{}))!
	mut s := edwards25519.new_scalar()
	s.set_canonical_bytes(signature[32..])!
	mut negated := edwards25519.Point{}
	negated.negate(key_point)
	mut r := edwards25519.Point{}
	r.vartime_double_scalar_base_mult(challenge, negated, s)
	return subtle.constant_time_compare(signature[..32], r.bytes()) == 1
}

// checksum_for finds a file's hash in the text of a SHA256SUMS file.
pub fn checksum_for(sums string, asset string) !string {
	for line in sums.split_into_lines() {
		fields := line.fields()
		if fields.len == 2 && fields[1].trim_left('*') == asset && fields[0].len == 64 {
			return fields[0].to_lower()
		}
	}
	return error('the release has no checksum for ${asset}')
}

// verify_file refuses a file whose SHA-256 is not the published one or, when there
// is a public key, that the key did not sign.
fn verify_file(path string, expected string, public_key string, signature string) ! {
	digests := digest_file(path)!
	if digests.sha256 != expected {
		return error('the download does not match its checksum, so nothing was installed')
	}
	if public_key == '' {
		return
	}
	valid := verify_ed25519ph(base64.decode(public_key), digests.sha512,
		base64.decode(signature.trim_space()))!
	if !valid {
		return error('the release signature is not valid, so nothing was installed')
	}
}
